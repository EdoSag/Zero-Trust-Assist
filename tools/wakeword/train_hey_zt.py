"""Trains the "Hey ZT" wake word model for ZT Assist (plan item AX0).

openWakeWord's way: thousands of computer-voiced "hey zee tee" clips and
look-alike phrases ("hey sweetie", "hey siri", "city"), mixed with room
echo and background noise, against hours of ordinary English speech. The
result is a small ONNX model that runs on the phone after openWakeWord's
two shared feature models.

Every input has an open licence that allows a paid app (see README.md),
and the whole recipe runs on a normal computer or a GitHub runner, no
graphics card needed. Steps that are done are skipped on a second run.

    python train_hey_zt.py --work work --size smoke   # minutes, checks the recipe
    python train_hey_zt.py --work work --size full    # hours, the real model

Voices are made by a second Python (see --generator-python), since the
voice generator needs newer libraries than the trainer.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import logging
import os
import random
import shutil
import subprocess
import tarfile
import time
import urllib.request
import zipfile
from pathlib import Path

import numpy as np
import scipy.io.wavfile
import soundfile

LOG = logging.getLogger("hey_zt")
RATE = 16000

# How it is said. Both spellings help the voice generator say "zee tee".
PHRASES = ["hey zee tee", "hey z t", "hey zeetee", "hey zee-tee"]

# Everyday sounds close to the phrase: it must stay quiet for these.
LOOK_ALIKES = [
    "hey sweetie", "hey siri", "hey cutie", "hey zed", "hey tea", "hey zee",
    "hey tee", "hey teddy", "hey petey", "hey katie", "hey kitty",
    "hey sweet tea", "hey sweet pea", "say city", "pay sweetie", "hey peter",
    "hey easy", "hey jd", "hey zz top", "hey seat", "hey see", "hazy tea",
    "a city", "the city", "hey google", "hey zoe", "hey dee", "hey ziggy",
    "hey bitty", "hey there", "heyday", "hey you see", "hey zero",
    "hey the tea", "hey buddy", "hey daddy", "hey mister", "hey lady",
    "easy peasy", "a sea breeze", "she is pretty", "he is ready",
]

# One sound away from the phrase. The first models learned these as "no"
# and caught only 9% to 31% of the phrase itself; the likely reason is that
# a computer voice saying "hey see tea" and one saying "hey zee tee"
# overlap. They are only counted now, and one variant still trains on them
# so the report shows what they cost.
NEAR_ALIKES = [
    "hey see tea", "hey city", "hey zitty", "hey ziti", "zee tee", "hey z c",
    "hey zeta", "hey dt", "hey vt", "hey ct", "hey pt", "hey jt", "okay zt",
    "easy tea", "hey t", "hey z",
]

# The models trained on the same sounds; the best on clips none of them saw
# is the one kept. Width is the size of the model's two inner layers.
VARIANTS = [
    dict(name="w32", width=32, near=False),
    dict(name="w64", width=64, near=False),
    dict(name="w128", width=128, near=False),
    dict(name="w64-near", width=64, near=True),
]

# Scores at or above the threshold are a wake. The lowest threshold that
# keeps false wakes at or under this many an hour is the one the phone gets.
THRESHOLDS = [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9]
MAX_FALSE_WAKES_PER_HOUR = 0.5

SIZES = {
    # clips per phrase group, test clips, training steps, rounds of
    # augmentation, hours of speech
    "smoke": dict(n=200, n_val=60, steps=600, rounds=1, speech_sets=["dev-clean"], fp_sets=["test-other"], fp_minutes=20),
    # medium and full learn "no" from 110 hours of speech (LibriSpeech
    # train-clean-100 too): 10 hours gave 40 false wakes an hour.
    "medium": dict(n=3000, n_val=500, steps=10000, rounds=1, speech_sets=["dev-clean", "test-clean", "train-clean-100"], fp_sets=["test-other"], fp_minutes=60),
    # About 4 hours on a hosted runner, inside GitHub's 6 hour limit.
    "full": dict(n=15000, n_val=1000, steps=40000, rounds=2, speech_sets=["dev-clean", "test-clean", "train-clean-100"], fp_sets=["test-other"], fp_minutes=0),
}

GENERATOR_URL = "https://github.com/rhasspy/piper-sample-generator/releases/download/v2.0.0/en_US-libritts_r-medium.pt"
LIBRISPEECH = "https://www.openslr.org/resources/12/{name}.tar.gz"
DEMAND = "https://zenodo.org/records/1227121/files/{env}_16k.zip?download=1"
DEMAND_ENVS = ["DKITCHEN", "DLIVING", "OOFFICE", "PCAFETER", "STRAFFIC", "TCAR", "NPARK", "OMEETING"]
RIR_REPO = "davidscripka/MIT_environmental_impulse_responses"


def download(url: str, target: Path) -> Path:
    if target.exists():
        return target
    target.parent.mkdir(parents=True, exist_ok=True)
    part = target.with_suffix(target.suffix + ".part")
    for attempt in range(5):
        try:
            LOG.info("Downloading %s", url)
            request = urllib.request.Request(url, headers={"User-Agent": "zt-wakeword-recipe"})
            with urllib.request.urlopen(request, timeout=120) as response, open(part, "wb") as out:
                shutil.copyfileobj(response, out, 1 << 20)
            part.rename(target)
            return target
        except OSError as error:
            LOG.warning("Download failed (%s), try %d", error, attempt + 1)
            time.sleep(5 * (attempt + 1))
    raise RuntimeError(f"Could not download {url}")


def write_wav(path: Path, audio: np.ndarray) -> None:
    pcm = np.clip(audio * 32767, -32768, 32767).astype(np.int16) if audio.dtype != np.int16 else audio
    scipy.io.wavfile.write(path, RATE, pcm)


# --- Inputs -----------------------------------------------------------------


def fetch_noise(work: Path) -> Path:
    """One microphone of each DEMAND recording: kitchens, offices, traffic."""
    out = work / "background"
    if (out / ".done").exists():
        return out
    out.mkdir(parents=True, exist_ok=True)
    for env in DEMAND_ENVS:
        archive = download(DEMAND.format(env=env), work / "downloads" / f"{env}_16k.zip")
        with zipfile.ZipFile(archive) as z:
            for name in z.namelist():
                if name.endswith("ch01.wav"):
                    (out / f"{env}.wav").write_bytes(z.read(name))
        archive.unlink()
    (out / ".done").touch()
    return out


def fetch_rirs(work: Path) -> Path:
    """Room echoes from the MIT survey of everyday spaces."""
    out = work / "rirs"
    if (out / ".done").exists():
        return out
    from huggingface_hub import snapshot_download

    raw = Path(snapshot_download(RIR_REPO, repo_type="dataset", local_dir=work / "downloads" / "rirs"))
    out.mkdir(parents=True, exist_ok=True)
    count = 0
    for path in raw.rglob("*.wav"):
        audio, rate = soundfile.read(path, dtype="float32", always_2d=True)
        audio = audio[:, 0]
        if rate != RATE:
            audio = resample(audio, rate)
        write_wav(out / f"rir{count:04d}.wav", audio)
        count += 1
    if count == 0:
        raise RuntimeError("No room echoes found")
    (out / ".done").touch()
    return out


def resample(audio: np.ndarray, rate: int) -> np.ndarray:
    from scipy.signal import resample_poly

    divisor = np.gcd(rate, RATE)
    return resample_poly(audio, RATE // divisor, rate // divisor).astype(np.float32)


def fetch_speech(work: Path, name: str) -> Path:
    """A LibriSpeech part as one folder of 16 kHz files."""
    out = work / "speech" / name
    if (out / ".done").exists():
        return out
    archive = download(LIBRISPEECH.format(name=name), work / "downloads" / f"{name}.tar.gz")
    out.mkdir(parents=True, exist_ok=True)
    with tarfile.open(archive) as tar:
        for member in tar:
            if member.name.endswith(".flac"):
                data = tar.extractfile(member)
                assert data is not None
                (out / Path(member.name).name).write_bytes(data.read())
    archive.unlink()
    (out / ".done").touch()
    return out


def speech_stream(folders: list[Path], limit_seconds: float = 0):
    """The speech of [folders] one file after another, as float32 arrays."""
    total = 0.0
    files = sorted(p for folder in folders for p in folder.glob("*.flac"))
    random.Random(7).shuffle(files)
    for path in files:
        audio, rate = soundfile.read(path, dtype="float32")
        if rate != RATE:
            audio = resample(audio, rate)
        yield audio
        total += len(audio) / RATE
        if limit_seconds and total >= limit_seconds:
            return


# --- Voices -----------------------------------------------------------------


def generate(work: Path, python: str, texts: list[str], folder: Path, count: int) -> None:
    """[count] clips of [texts] in many voices, spread over the texts."""
    # Clips of another list of texts (an older recipe) are thrown away.
    marker = folder / ".texts"
    wanted = hashlib.sha256("\n".join(texts).encode()).hexdigest()[:16]
    if folder.exists() and (not marker.exists() or marker.read_text() != wanted):
        shutil.rmtree(folder)
    folder.mkdir(parents=True, exist_ok=True)
    marker.write_text(wanted)
    have = len(list(folder.glob("*.wav")))
    if have >= count * 0.95:
        return
    model = download(GENERATOR_URL, work / "downloads" / "en_US-libritts_r-medium.pt")
    # The generator reads its settings from a file beside the model, kept in
    # the generator's source folder.
    config = model.with_name(model.name + ".json")
    if not config.exists():
        source = Path(os.environ.get("GENERATOR_PATH", ".")) / "models" / config.name
        shutil.copy(source, config)
    per_text = max(1, (count - have) // len(texts) + 1)
    for i, text in enumerate(texts):
        part = folder / f"part{i:03d}"
        if part.exists():
            shutil.rmtree(part)
        subprocess.run(
            [python, "-m", "piper_sample_generator", text, "--model", str(model),
             "--max-samples", str(per_text), "--batch-size", "10",
             "--length-scales", "0.8", "0.9", "1.0", "1.1", "1.25",
             "--noise-scales", "0.667", "0.85", "--noise-scale-ws", "0.8", "1.0",
             "--output-dir", str(part)],
            check=True,
            # The generator's source folder, which holds piper_train.
            env={**os.environ, "PYTHONPATH": os.environ.get("GENERATOR_PATH", "")},
        )
        for clip in part.glob("*.wav"):
            audio, rate = soundfile.read(clip, dtype="float32")
            if rate != RATE:
                audio = resample(audio, rate)
            write_wav(folder / f"t{i:03d}_{clip.stem}.wav", audio)
        shutil.rmtree(part)


# --- Features ---------------------------------------------------------------


def clip_length(folder: Path) -> int:
    lengths = []
    clips = list(folder.glob("*.wav"))
    for path in random.Random(1).sample(clips, min(50, len(clips))):
        _, audio = scipy.io.wavfile.read(path)
        lengths.append(len(audio))
    total = int(round(np.median(lengths) / 1000) * 1000) + 12000
    return max(32000, total) if abs(total - 32000) > 4000 else 32000


def clip_features(folder: Path, output: Path, total_length: int, background: Path, rirs: Path, rounds: int) -> None:
    from openwakeword.data import augment_clips
    from openwakeword.utils import compute_features_from_generator

    if output.exists():
        return
    clips = [str(p) for p in folder.glob("*.wav")] * rounds
    random.shuffle(clips)
    generator = augment_clips(
        clips, total_length=total_length, batch_size=64,
        background_clip_paths=[str(p) for p in background.glob("*.wav")],
        RIR_paths=[str(p) for p in rirs.glob("*.wav")],
    )
    compute_features_from_generator(generator, n_total=len(clips), clip_duration=total_length,
                                    output_file=str(output), device="cpu", ncpu=max(1, (os.cpu_count() or 2) // 2))


def speech_features(folders: list[Path], output: Path, total_length: int, background: Path, rirs: Path) -> None:
    """Ordinary speech cut into clips of the model's length: all must be no.

    The phrase clips get room echo and noise, so the speech gets the same,
    in the same share: otherwise the model learns that echo or noise means
    yes. One clip in ten is noise alone (a kitchen, a street), also no.
    """
    from scipy.signal import fftconvolve
    from openwakeword.utils import compute_features_from_generator

    if output.exists():
        return
    noises = []
    for path in sorted(background.glob("*.wav")):
        if not path.name.startswith("talk_"):
            noises.append(soundfile.read(path, dtype="float32")[0])
    echoes = [soundfile.read(path, dtype="float32")[0] for path in sorted(rirs.glob("*.wav"))]
    rng = np.random.default_rng(11)

    def noise_piece() -> np.ndarray:
        noise = noises[rng.integers(len(noises))]
        start = rng.integers(0, max(1, len(noise) - total_length))
        piece = noise[start:start + total_length]
        return np.pad(piece, (0, total_length - len(piece)))

    def roughen(clip: np.ndarray) -> np.ndarray:
        if echoes and rng.random() < 0.5:
            echo = echoes[rng.integers(len(echoes))]
            clip = fftconvolve(clip, echo)[:total_length].astype(np.float32)
        if noises and rng.random() < 0.75:
            noise = noise_piece()
            snr = rng.uniform(0, 20)
            power = np.mean(clip ** 2) + 1e-9
            noise_power = np.mean(noise ** 2) + 1e-9
            clip = clip + noise * np.sqrt(power / (noise_power * 10 ** (snr / 10)))
        peak = np.max(np.abs(clip)) + 1e-9
        return clip / peak * rng.uniform(0.1, 0.9)

    seconds = 0.0
    for audio in speech_stream(folders):
        seconds += len(audio) / RATE
    n_speech = int(seconds * RATE // total_length)
    n_total = n_speech + (n_speech // 9 if noises else 0)

    def batches():
        buffer = np.zeros(0, dtype=np.float32)
        batch = []
        made = 0

        def add(clip: np.ndarray):
            batch.append((np.clip(clip, -1, 1) * 32767).astype(np.int16))

        for audio in speech_stream(folders):
            buffer = np.concatenate([buffer, audio])
            while len(buffer) >= total_length:
                add(roughen(buffer[:total_length]))
                buffer = buffer[total_length:]
                made += 1
                if noises and made % 9 == 0:
                    noise = noise_piece()
                    add(noise / (np.max(np.abs(noise)) + 1e-9) * rng.uniform(0.05, 0.9))
                if len(batch) >= 64:
                    yield np.stack(batch[:64])
                    del batch[:64]
        if batch:
            yield np.stack(batch)

    compute_features_from_generator(batches(), n_total=n_total, clip_duration=total_length,
                                    output_file=str(output), device="cpu", ncpu=max(1, (os.cpu_count() or 2) // 2))


def stream_features(folders: list[Path], output: Path, limit_minutes: float) -> float:
    """Long speech as one stream of feature frames, for counting false wakes.
    Returns the hours it holds."""
    from openwakeword.utils import AudioFeatures

    hours_file = output.with_suffix(".hours")
    if output.exists() and hours_file.exists():
        return float(hours_file.read_text())
    features = AudioFeatures(device="cpu")
    frames = []
    seconds = 0.0
    chunk = np.zeros(0, dtype=np.float32)
    for audio in speech_stream(folders, limit_minutes * 60):
        chunk = np.concatenate([chunk, audio])
        if len(chunk) >= RATE * 600:
            frames.append(features._get_embeddings((chunk * 32767).astype(np.int16)))
            seconds += len(chunk) / RATE
            chunk = np.zeros(0, dtype=np.float32)
    if len(chunk) > RATE * 5:
        frames.append(features._get_embeddings((chunk * 32767).astype(np.int16)))
        seconds += len(chunk) / RATE
    np.save(output, np.vstack(frames).astype(np.float32))
    hours_file.write_text(str(seconds / 3600))
    return seconds / 3600


# --- Training ---------------------------------------------------------------


def train(work: Path, features: Path, total_length: int, steps: int, variant: dict) -> Path:
    import torch
    from openwakeword.data import mmap_batch_generator
    from openwakeword.train import Model
    from openwakeword.utils import AudioFeatures

    shape = AudioFeatures(device="cpu").get_embedding_shape(total_length // 16000)
    oww = Model(n_classes=1, input_shape=shape, model_type="dnn", layer_dim=variant["width"],
                seconds_per_example=1280 * shape[0] / 16000)

    def fit(x, n=shape[0]):
        # Clips a little longer than whole seconds keep their last frames,
        # where the phrase ends.
        return x[:, -n:] if x.shape[1] > n else x

    files = {
        "speech": str(features / "speech_train.npy"),
        "positive": str(features / "positive_train.npy"),
        "adversarial_negative": str(features / "lookalike_train.npy"),
    }
    per_class = {"speech": 1024, "positive": 50, "adversarial_negative": 50}
    if variant["near"]:
        files["near"] = str(features / "near_train.npy")
        per_class["near"] = 15
    batches = mmap_batch_generator(
        files,
        n_per_class=per_class,
        data_transform_funcs={key: fit for key in files},
        label_transform_funcs={key: (lambda x: [1 for _ in x]) if key == "positive" else (lambda x: [0 for _ in x]) for key in files},
    )

    class Batches(torch.utils.data.IterableDataset):
        def __iter__(self):
            return batches

    x_train = torch.utils.data.DataLoader(Batches(), batch_size=None, num_workers=0)
    fp = np.load(features / "fp_stream.npy")
    # The first half of the long speech steers the training; the second
    # half is only for the final count (see evaluate).
    fp = fp[: len(fp) // 2]
    fp = np.array([fp[i:i + shape[0]] for i in range(0, fp.shape[0] - shape[0], 1)])
    x_fp = torch.utils.data.DataLoader(
        torch.utils.data.TensorDataset(torch.from_numpy(fp), torch.from_numpy(np.zeros(len(fp), dtype=np.float32))),
        batch_size=len(fp),
    )
    pos = fit(np.load(features / "positive_test.npy"))
    neg = fit(np.load(features / "lookalike_test.npy"))
    labels = np.hstack((np.ones(len(pos)), np.zeros(len(neg)))).astype(np.float32)
    x_val = torch.utils.data.DataLoader(
        torch.utils.data.TensorDataset(torch.from_numpy(np.vstack((pos, neg))), torch.from_numpy(labels)),
        batch_size=len(labels),
    )
    best = oww.auto_train(X_train=x_train, X_val=x_val, false_positive_val_data=x_fp, steps=steps,
                          max_negative_weight=1500, target_fp_per_hour=0.2)
    out = work / "variants"
    out.mkdir(exist_ok=True)
    name = "hey_zt_" + variant["name"].replace("-", "_")
    oww.export_model(model=best, model_name=name, output_dir=str(out))
    return out / f"{name}.onnx"


def count_wakes(scores: np.ndarray, threshold: float) -> int:
    """Hits closer than 2 seconds (25 frames of 80 ms) count as one wake."""
    wakes, last = 0, -1000
    for i in np.flatnonzero(scores >= threshold):
        if i - last > 25:
            wakes += 1
            last = i
    return wakes


def pick_threshold(rows: list[dict]) -> dict:
    """The row that catches most while false wakes stay under the limit;
    when none does, the row with the fewest false wakes."""
    quiet = [row for row in rows if row["false_wakes_per_hour"] <= MAX_FALSE_WAKES_PER_HOUR]
    if quiet:
        return max(quiet, key=lambda row: (row["caught"], row["threshold"]))
    return min(rows, key=lambda row: (row["false_wakes_per_hour"], -row["caught"]))


def evaluate(model: Path, features: Path, fp_hours: float) -> dict:
    """Catches and false wakes of the exported model as the phone counts
    them, on clips and speech the training never saw, at every threshold."""
    import onnxruntime as ort

    session = ort.InferenceSession(str(model), providers=["CPUExecutionProvider"])
    name = session.get_inputs()[0].name
    frames = session.get_inputs()[0].shape[1]
    # openWakeWord exports a model that takes one window at a time, as the
    # phone feeds it; a model with a free batch size gets 512.
    fixed = session.get_inputs()[0].shape[0]
    step = fixed if isinstance(fixed, int) and fixed > 0 else 512

    def scores(x: np.ndarray) -> np.ndarray:
        out = []
        for i in range(0, len(x), step):
            out.append(session.run(None, {name: x[i:i + step].astype(np.float32)})[0].reshape(-1))
        return np.concatenate(out) if out else np.zeros(0)

    pos = scores(np.load(features / "positive_final.npy")[:, -frames:])
    neg = scores(np.load(features / "lookalike_final.npy")[:, -frames:])
    near = scores(np.load(features / "near_final.npy")[:, -frames:])
    stream = np.load(features / "fp_stream.npy")
    stream = stream[len(stream) // 2:]
    hours = fp_hours / 2
    stream_scores = scores(np.array([stream[i:i + frames] for i in range(0, len(stream) - frames, 1)]))
    rows = []
    for threshold in THRESHOLDS:
        wakes = count_wakes(stream_scores, threshold)
        rows.append({
            "threshold": threshold,
            "caught": round(float((pos >= threshold).mean()), 4),
            "woke_on_look_alikes": round(float((neg >= threshold).mean()), 4),
            "woke_on_near_alikes": round(float((near >= threshold).mean()), 4),
            "false_wakes": wakes,
            "false_wakes_per_hour": round(wakes / hours, 3) if hours else 0.0,
        })
    return {
        "picked": pick_threshold(rows),
        "thresholds": rows,
        "speech_hours": round(hours, 2),
        "frames": int(frames),
        "bytes": model.stat().st_size,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--work", type=Path, default=Path("work"))
    parser.add_argument("--size", choices=sorted(SIZES), default="smoke")
    parser.add_argument("--generator-python", default=os.environ.get("GENERATOR_PYTHON", "python3"))
    parser.add_argument("--model-name", default="hey_zt")
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s")
    random.seed(7)
    np.random.seed(7)
    size = SIZES[args.size]
    work: Path = args.work.resolve()
    work.mkdir(parents=True, exist_ok=True)
    timings: dict[str, float] = {}

    def step(name: str):
        class Timer:
            def __enter__(self):
                LOG.info("=== %s", name)
                self.start = time.time()

            def __exit__(self, *_):
                timings[name] = round(time.time() - self.start, 1)
                LOG.info("=== %s took %.0f s", name, timings[name])

        return Timer()

    with step("inputs"):
        background = fetch_noise(work)
        rirs = fetch_rirs(work)
        speech = [fetch_speech(work, name) for name in size["speech_sets"]]
        fp_speech = [fetch_speech(work, name) for name in size["fp_sets"]]
        # Talk underneath the phrase, like a TV in the room.
        talk = fetch_speech(work, "dev-other")
        for path in sorted(talk.glob("*.flac"))[:400]:
            target = background / f"talk_{path.stem}.wav"
            if not target.exists():
                audio, rate = soundfile.read(path, dtype="float32")
                write_wav(target, audio if rate == RATE else resample(audio, rate))

    clips = work / "clips"
    with step("voices"):
        generate(work, args.generator_python, PHRASES, clips / "positive_train", size["n"])
        generate(work, args.generator_python, PHRASES, clips / "positive_test", size["n_val"])
        generate(work, args.generator_python, LOOK_ALIKES, clips / "lookalike_train", size["n"])
        generate(work, args.generator_python, LOOK_ALIKES, clips / "lookalike_test", size["n_val"])
        generate(work, args.generator_python, NEAR_ALIKES, clips / "near_train", size["n"] // 4)
        # Never shown to the training, not even to choose when to stop:
        # the report's numbers come from these.
        generate(work, args.generator_python, PHRASES, clips / "positive_final", size["n_val"])
        generate(work, args.generator_python, LOOK_ALIKES, clips / "lookalike_final", size["n_val"])
        generate(work, args.generator_python, NEAR_ALIKES, clips / "near_final", size["n_val"])

    total_length = clip_length(clips / "positive_test")
    LOG.info("Clip length %d samples", total_length)
    # Kept apart by size and clip length, so a second run with another
    # size never trains on the first one's numbers.
    features = work / f"features-{args.size}-{total_length}"
    features.mkdir(exist_ok=True)
    with step("features"):
        for group, rounds in [("positive_train", size["rounds"]), ("lookalike_train", size["rounds"]),
                              ("near_train", size["rounds"]), ("positive_test", 1), ("lookalike_test", 1),
                              ("positive_final", 1), ("lookalike_final", 1), ("near_final", 1)]:
            clip_features(clips / group, features / f"{group}.npy", total_length, background, rirs, rounds)
        speech_features(speech, features / "speech_train.npy", total_length, background, rirs)
        fp_hours = stream_features(fp_speech, features / "fp_stream.npy", size["fp_minutes"])

    out = work / "model"
    out.mkdir(exist_ok=True)
    results = {}
    for variant in VARIANTS:
        with step(f"training {variant['name']}"):
            model = train(work, features, total_length, size["steps"], variant)
            results[variant["name"]] = dict(evaluate(model, features, fp_hours), file=str(model))
        LOG.info("%s: %s", variant["name"], json.dumps(results[variant["name"]]["picked"]))

    # The winner: under the false wake limit first, then most caught.
    def rank(name: str):
        picked = results[name]["picked"]
        return (picked["false_wakes_per_hour"] <= MAX_FALSE_WAKES_PER_HOUR, picked["caught"])

    winner = max(results, key=rank)
    shutil.copy(results[winner]["file"], out / f"{args.model_name}.onnx")
    for result in results.values():
        del result["file"]
    report = {
        "winner": winner,
        "threshold": results[winner]["picked"]["threshold"],
        "caught_test_phrases": results[winner]["picked"]["caught"],
        "woke_on_look_alikes": results[winner]["picked"]["woke_on_look_alikes"],
        "false_wakes_per_hour": results[winner]["picked"]["false_wakes_per_hour"],
        "variants": results,
        "size": args.size, "clip_samples": total_length, "seconds": timings,
        "phrases": PHRASES, "look_alikes": len(LOOK_ALIKES), "near_alikes": len(NEAR_ALIKES),
    }
    (out / "report.json").write_text(json.dumps(report, indent=2))
    LOG.info("Report:\n%s", json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
