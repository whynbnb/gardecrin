#include "biometric_plugin.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Security.Credentials.h>
#include <winrt/Windows.Security.Credentials.UI.h>

#include <windows.h>

#include <optional>
#include <string>

namespace {

constexpr const wchar_t* kResource = L"gardecrin";
constexpr const wchar_t* kUser = L"master-password";

// Flutter standard codec transmits Dart strings as UTF-8. Widen/narrow using
// the Win32 UTF-8 code page instead of byte-wise casts so non-ASCII master
// passwords survive the round-trip.
std::wstring ToWide(const std::string& value) {
  if (value.empty()) return {};
  int size = MultiByteToWideChar(CP_UTF8, 0, value.data(),
                                 static_cast<int>(value.size()), nullptr, 0);
  if (size <= 0) return {};
  std::wstring out(static_cast<size_t>(size), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, value.data(), static_cast<int>(value.size()),
                      out.data(), size);
  return out;
}

std::string ToNarrow(const std::wstring& value) {
  if (value.empty()) return {};
  int size = WideCharToMultiByte(CP_UTF8, 0, value.data(),
                                 static_cast<int>(value.size()), nullptr, 0,
                                 nullptr, nullptr);
  if (size <= 0) return {};
  std::string out(static_cast<size_t>(size), '\0');
  WideCharToMultiByte(CP_UTF8, 0, value.data(), static_cast<int>(value.size()),
                      out.data(), size, nullptr, nullptr);
  return out;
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

bool StoreSecret(const std::wstring& secret) {
  try {
    auto vault = Vault();
    try {
      auto existing = vault.RetrieveAll(kResource, kUser);
      for (uint32_t i = 0; i < existing.Size(); ++i) {
        vault.Remove(existing.GetAt(i));
      }
    } catch (...) {
    }
    winrt::Windows::Security::Credentials::PasswordCredential credential(
        kResource, kUser, secret);
    vault.Add(credential);
    return true;
  } catch (...) {
    return false;
  }
}

bool RequestVerification() {
  using winrt::Windows::Security::Credentials::UI::UserConsentVerifier;
  using winrt::Windows::Security::Credentials::UI::UserConsentVerificationResult;
  try {
    auto result = UserConsentVerifier::RequestVerificationAsync(
        L"Verify your identity to unlock the vault").get();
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
          auto* secret = std::get_if<std::string>(&it->second);
          if (secret == nullptr) {
            result->Error("ARG", "secret must be a string");
            return;
          }
          result->Success(Value(StoreSecret(ToWide(*secret))));
        } else if (call.method_name() == "loadSecret") {
          // Require verification before releasing the stored secret so the
          // unlock flow only shows a single prompt and cannot bypass auth.
          if (!RequestVerification()) {
            result->Success();
            return;
          }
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
