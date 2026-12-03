#include "biometric_plugin.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Security.Credentials.h>
#include <winrt/Windows.Security.Credentials.UI.h>

#include <optional>
#include <string>

namespace {

constexpr const wchar_t* kResource = L"gardecrin";
constexpr const wchar_t* kUser = L"master-password";

std::wstring ToWide(const std::string& value) {
  return std::wstring(value.begin(), value.end());
}

std::string ToNarrow(const std::wstring& value) {
  return std::string(value.begin(), value.end());
}

winrt::Windows::Security::Credentials::PasswordVault Vault() {
  return winrt::Windows::Security::Credentials::PasswordVault();
}

bool HasSecret() {
  try {
    auto found = Vault().RetrieveAll(kResource, kUser);
    return found.Size() > 0;
  } catch (...) {
    return false;
  }
}

std::optional<std::wstring> StoredSecret() {
  try {
    auto found = Vault().RetrieveAll(kResource, kUser);
    if (found.Size() > 0) {
      auto credential = found.GetAt(0);
      credential.RetrievePassword();
      return credential.Password();
    }
  } catch (...) {
  }
  return std::nullopt;
}

void StoreSecret(const std::wstring& secret) {
  auto vault = Vault();
  try {
    auto existing = vault.RetrieveAll(kResource, kUser);
    for (uint32_t i = 0; i < existing.Size(); ++i) {
      vault.Remove(existing.GetAt(i));
    }
  } catch (...) {
  }
  winrt::Windows::Security::Credentials::PasswordCredential credential(kResource, kUser, secret);
  vault.Add(credential);
}

bool RequestVerification() {
  using winrt::Windows::Security::Credentials::UI::UserConsentVerifier;
  using winrt::Windows::Security::Credentials::UI::UserConsentVerificationResult;
  try {
    auto result = UserConsentVerifier::RequestVerificationAsync(L"验证身份以解锁密码库").get();
    return result == UserConsentVerificationResult::Consented;
  } catch (...) {
    return false;
  }
}

bool BiometricAvailable() {
  using winrt::Windows::Security::Credentials::UI::UserConsentVerifier;
  using winrt::Windows::Security::Credentials::UI::UserConsentVerificationResult;
  try {
    auto availability = UserConsentVerifier::CheckAvailabilityAsync().get();
    return availability == winrt::Windows::Security::Credentials::UI::UserConsentVerificationResult::Available;
  } catch (...) {
    return false;
  }
}

}  // namespace

void RegisterBiometricPlugin(flutter::BinaryMessenger* messenger) {
  auto channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "dev.gardecrin/biometric", &flutter::StandardMethodCodec::GetInstance());

  channel->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        using Value = flutter::EncodableValue;
        const auto& args = call.arguments();

        if (call.method_name() == "isAvailable") {
          result->Success(Value(BiometricAvailable()));
        } else if (call.method_name() == "hasSecret") {
          result->Success(Value(HasSecret()));
        } else if (call.method_name() == "authenticate") {
          result->Success(Value(RequestVerification()));
        } else if (call.method_name() == "storeSecret") {
          auto* map = args == nullptr ? nullptr : std::get_if<flutter::EncodableMap>(args);
          if (map == nullptr) {
            result->Error("ARG", "arguments missing");
            return;
          }
          auto it = map->find(flutter::EncodableValue("secret"));
          if (it == map->end()) {
            result->Error("ARG", "secret missing");
            return;
          }
          auto secret = std::get<std::string>(it->second);
          StoreSecret(ToWide(secret));
          result->Success(Value(true));
        } else if (call.method_name() == "loadSecret") {
          auto secret = StoredSecret();
          if (secret) {
            result->Success(Value(ToNarrow(*secret)));
          } else {
            result->Success();
          }
        } else if (call.method_name() == "deleteSecret") {
          try {
            auto found = Vault().RetrieveAll(kResource, kUser);
            for (uint32_t i = 0; i < found.Size(); ++i) {
              Vault().Remove(found.GetAt(i));
            }
          } catch (...) {
          }
          result->Success(Value(true));
        } else {
          result->NotImplemented();
        }
      });

  // The channel must stay alive for the lifetime of the engine.
  static std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> keep_alive;
  keep_alive = std::move(channel);
}
