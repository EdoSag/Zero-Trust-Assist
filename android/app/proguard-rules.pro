# ONNX Runtime (the "Hey ZT" listener) finds its Java classes from native
# code by name: OnnxTensor, TensorInfo, OrtException and the rest. A release
# build renames or drops them otherwise, and the listener's process dies the
# moment it loads a model, with nothing on screen.
-keep class ai.onnxruntime.** { *; }
