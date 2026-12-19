import 'web_login_lifecycle_test.dart' show registerLogoutLoginTest;

void main() {
  registerLogoutLoginTest('windows_native_popup');
  registerLogoutLoginTest('android_native_popup');
  registerLogoutLoginTest('windows_verify_timeout');
  registerLogoutLoginTest('windows_cancel_before_launch');
}
