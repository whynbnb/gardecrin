#ifndef RUNNER_BIOMETRIC_PLUGIN_H_
#define RUNNER_BIOMETRIC_PLUGIN_H_

#include <flutter/binary_messenger.h>

// Registers the native Windows Hello / Credential Manager channel.
void RegisterBiometricPlugin(flutter::BinaryMessenger* messenger);

#endif  // RUNNER_BIOMETRIC_PLUGIN_H_
