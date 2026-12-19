import 'web_login_lifecycle_test.dart' show registerLogoutLoginTest;

void main() {
  registerLogoutLoginTest('windows_timeout');
  registerLogoutLoginTest('windows_timeout_error');
  registerLogoutLoginTest('windows_timeout_popup');
  registerLogoutLoginTest('windows_navigation');
}
