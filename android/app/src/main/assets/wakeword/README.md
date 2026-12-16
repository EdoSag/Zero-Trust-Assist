# Hey ZT models

Read by HeyZtDetector (android/app/src/main/kotlin/.../HeyZtDetector.kt).

- `melspectrogram.onnx`, `embedding_model.onnx`: openWakeWord v0.5.1 release
  files (https://github.com/dscripka/openWakeWord/releases/tag/v0.5.1),
  Apache-2.0. The embedding model is openWakeWord's ONNX copy of Google's
  speech_embedding model (Apache-2.0). Unchanged; the training recipe in
  tools/wakeword makes its features with the same two models.
- `hey_zt.onnx`: trained by tools/wakeword (the "Hey ZT wake word" workflow),
  full size, run 46326095780 (recipe at ddc5300). Its own check: 31% of
  test phrases caught (synthetic voices with heavy noise and echo), 6.7
  false wakes an hour on 5.3 hours of read speech, at 0.5. Both sets also
  picked the best training checkpoint, so these numbers flatter it. A first
  model for the phone test, not yet good enough to ship.
  A model copied to the app's files folder as `wakeword/hey_zt.onnx` is used
  instead, for trying a new one.

A LiveKit WakeWord model (tools/wakeword-livekit) can take `hey_zt.onnx`'s
place: it is one file that takes the sound itself, and needs neither of the
two openWakeWord files above. WakeScorer.kt tells the kinds apart by the
model's inputs.
