# "Hey ZT" wake word

The recipe for ZT Assist's wake word model (plan item AX0 in
`reports/zt-assist-actions-plan.md`). It follows openWakeWord's method and
runs on any computer or a GitHub runner, with no graphics card.

## Run it

- **On GitHub:** Actions → "Hey ZT wake word" → Run workflow → `full`. It
  takes a few hours. The model (`hey_zt.onnx`) and `report.json` are kept
  as the run's download for 30 days. Medium and full runs also push them
  as a branch named `wake-word/model-<run id>`, to copy into the app.
- **Check sizes:** `smoke` takes minutes and only checks the recipe runs
  (its model is too small to hear the phrase). `medium` takes about 1.5
  hours and shows the model learns. A pull request that changes
  `tools/wakeword` runs `full`.
- **On a computer:** two Python environments, as in the workflow:
  `requirements-voices.txt` (Python 3.11), with a clone of
  piper-sample-generator at commit 2971426 in `GENERATOR_PATH` (its
  release leaves out the `piper_train` code it needs), and `requirements-train.txt` plus
  `pip install --no-deps openwakeword==0.6.0` (Python 3.10). Then
  `GENERATOR_PYTHON=/path/to/voices/python python train_hey_zt.py --size full`.

## What goes in

| Part | Source | Licence (re-check before a release) |
|---|---|---|
| The phrase and the look-alikes, in about 900 computer voices | piper-sample-generator with its LibriTTS-R generator | Code MIT; LibriTTS-R CC BY 4.0 |
| Ordinary speech the model must ignore, and the false wake count | LibriSpeech dev-clean, test-clean, train-clean-100 (110 hours, with the same echo and noise as the phrase), test-other for the count | CC BY 4.0 |
| Talk under the phrase, like a TV | LibriSpeech dev-other | CC BY 4.0 |
| Kitchen, office, cafe, street, car and park noise | DEMAND (one microphone per place) | CC BY-SA 3.0 |
| Room echo | MIT survey of everyday spaces, via openWakeWord's author on Hugging Face | To confirm |
| Feature models (sound to numbers) | openWakeWord release v0.5.1 | Apache 2.0 (from Google's speech embedding) |

openWakeWord's ready-made wake word models are non-commercial and are not
used. Its large ready-made negative feature set is not used either, for
the same reason: our negatives are computed from LibriSpeech.

## Known gaps in this first version

- **Hebrew speakers:** the voices are English only. Hebrew speakers say the
  same sounds, but Hebrew speech among the negatives (for example FLEURS,
  CC BY 4.0) and Hebrew-accented voices come next.
- **Negatives:** about 110 hours of read speech plus noise, far less than
  openWakeWord's 2,000 hours (ACAV100M, which is non-commercial only, so
  not used). With 11 hours the medium model woke 40 times an hour on
  speech it had not heard. More permissive speech (LibriSpeech
  train-clean-360, FLEURS) is the next step if needed.

## Pass marks (from the plan)

At least 90 of 100 catches in a quiet room and 75 of 100 with a TV on, and
at most 1 false wake in 8 hours of talk. `report.json` gives the computer's
own estimate: catches on held-back clips, wakes on look-alikes, and false
wakes per hour of speech. The phone test gives the real numbers.

## How the model is picked

The recipe trains four models on the same sounds (three sizes, and one
that also learns the "one sound away" phrases as "no") and scores each on
clips and speech the training never saw, at nine thresholds. For each
model it takes the threshold that catches most while staying at or under
0.5 false wakes an hour, and keeps the model that catches most. The
report names the winner and its threshold; the app must use that
threshold (`HeyZtListenerService.DEFAULT_THRESHOLD`).

Phrases one sound away from "hey zee tee" ("hey see tea", "hey CT") are
no longer "no" examples for three of the four models: with them the first
models caught 9% to 31% of the phrase. The report still counts how often
each model wakes on them.
