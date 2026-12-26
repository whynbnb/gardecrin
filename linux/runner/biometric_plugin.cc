#include "biometric_plugin.h"

#include <array>
#include <cstdlib>
#include <cstring>
#include <cstdio>
#include <memory>
#include <string>

namespace {

std::string ReadCommand(const char* command) {
  std::string output;
  std::array<char, 256> buffer{};
  FILE* pipe = popen(command, "r");
  if (pipe == nullptr) return output;
  while (fgets(buffer.data(), static_cast<int>(buffer.size()), pipe) != nullptr) {
    output += buffer.data();
  }
  pclose(pipe);
  while (!output.empty() && (output.back() == '\n' || output.back() == '\r')) {
    output.pop_back();
  }
  return output;
}

int RunCommand(const char* command) {
  return system(command) == 0 ? 0 : 1;
}

bool CommandExists(const char* name) {
  std::string command = std::string("command -v ") + name + " >/dev/null 2>&1";
  return RunCommand(command.c_str()) == 0;
}

std::string SecretToolCommand(const std::string& action) {
  return "secret-tool " + action +
         " service dev.gardecrin account master-password 2>/dev/null";
}

void Respond(FlMethodCall* call, FlValue* value) {
  g_autoptr(GError) error = nullptr;
  if (!fl_method_call_respond_success(call, value, &error)) {
    g_warning("biometric response failed: %s", error->message);
  }
}

void HandleMethodCall(FlMethodChannel* channel,
                      FlMethodCall* call,
                      gpointer user_data) {
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);

  if (g_strcmp0(method, "isAvailable") == 0) {
    Respond(call, fl_value_new_bool(CommandExists("secret-tool")));
  } else if (g_strcmp0(method, "hasSecret") == 0) {
    const std::string output = ReadCommand((SecretToolCommand("lookup")).c_str());
    Respond(call, fl_value_new_bool(!output.empty()));
  } else if (g_strcmp0(method, "authenticate") == 0) {
    // Linux has no single cross-desktop biometric API. Use polkit (pkexec)
    // which delegates to the desktop's authentication agent, including
    // fingerprint readers where configured.
    bool ok = false;
    if (CommandExists("pkexec")) {
      ok = RunCommand("timeout 30 pkexec --user root true >/dev/null 2>&1") == 0;
    } else if (CommandExists("fprintd-verify")) {
      ok = RunCommand("timeout 30 fprintd-verify $(id -un) >/dev/null 2>&1") == 0;
    }
    Respond(call, fl_value_new_bool(ok));
  } else if (g_strcmp0(method, "storeSecret") == 0) {
    FlValue* secret_value = fl_value_lookup_string(args, "secret");
    bool ok = false;
    if (secret_value != nullptr && CommandExists("secret-tool")) {
      std::string command = SecretToolCommand("store --label=Gardecrin");
      FILE* pipe = popen(command.c_str(), "w");
      if (pipe != nullptr) {
        const gchar* secret = fl_value_get_string(secret_value);
        fwrite(secret, 1, strlen(secret), pipe);
        ok = pclose(pipe) == 0;
      }
    }
    Respond(call, fl_value_new_bool(ok));
  } else if (g_strcmp0(method, "loadSecret") == 0) {
    // Verify identity before releasing the secret so unlock only needs one
    // authentication prompt (and loadSecret cannot bypass authentication).
    bool verified = false;
    if (CommandExists("pkexec")) {
      verified = RunCommand("timeout 30 pkexec --user root true >/dev/null 2>&1") == 0;
    } else if (CommandExists("fprintd-verify")) {
      verified = RunCommand("timeout 30 fprintd-verify $(id -un) >/dev/null 2>&1") == 0;
    }
    if (!verified) {
      Respond(call, fl_value_new_null());
      return;
    }
    const std::string output = ReadCommand((SecretToolCommand("lookup")).c_str());
    Respond(call, output.empty() ? fl_value_new_null()
                                 : fl_value_new_string(output.c_str()));
  } else if (g_strcmp0(method, "deleteSecret") == 0) {
    const bool ok = RunCommand((SecretToolCommand("clear") + " >/dev/null 2>&1").c_str()) == 0;
    Respond(call, fl_value_new_bool(ok));
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
  }
}

}  // namespace

void register_biometric_plugin(FlEngine* engine) {
  FlBinaryMessenger* messenger = fl_engine_get_binary_messenger(engine);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  static FlMethodChannel* channel = nullptr;
  channel = fl_method_channel_new(messenger, "dev.gardecrin/biometric",
                                  FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, HandleMethodCall, nullptr,
                                            nullptr);
}
