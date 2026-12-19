import 'web_login_lifecycle_test.dart' show registerLogoutLoginTest;

void main() {
  registerLogoutLoginTest('windows_browser_first');
  registerLogoutLoginTest('android_browser_first');
  registerLogoutLoginTest('windows_browser_to_embedded');
  registerLogoutLoginTest('windows_cancel_before_launch');
}
