import 'web_login_lifecycle_test.dart' show registerWindowsLogoutTest;

void main() {
  registerWindowsLogoutTest();
  registerWindowsLogoutTest(failAtLogout: true);
}
