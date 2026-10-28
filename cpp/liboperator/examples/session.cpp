#include <operator/operator.hpp>
#include <iostream>
int main() {
  operator_sdk::XrSession session;
  session.start();
  if (auto frame = session.wait_next(0, 5000)) std::cout << frame->json << '\n';
  session.close();
}
