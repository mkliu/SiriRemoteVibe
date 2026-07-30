#include <atomic>
#include <cerrno>
#include <chrono>
#include <csignal>
#include <cstdint>
#include <cstdlib>
#include <filesystem>
#include <iostream>
#include <memory>
#include <pqrs/karabiner/driverkit/virtual_hid_device_driver.hpp>
#include <pqrs/karabiner/driverkit/virtual_hid_device_service.hpp>
#include <pqrs/local_datagram.hpp>
#include <sstream>
#include <string>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <thread>
#include <unistd.h>

namespace {
constexpr const char* socket_path =
    "/Library/Application Support/com.mkliu.siriremotevibe/virtualhid.sock";
std::atomic<bool> exit_requested(false);

using client_t =
    pqrs::karabiner::driverkit::virtual_hid_device_service::client;
using namespace pqrs::karabiner::driverkit::virtual_hid_device_driver;

void post_pointer(client_t& client, int x, int y, unsigned buttons,
                  int vertical_wheel, int horizontal_wheel) {
  hid_report::pointing_input report;
  report.x = static_cast<uint8_t>(static_cast<int8_t>(x));
  report.y = static_cast<uint8_t>(static_cast<int8_t>(y));
  report.vertical_wheel =
      static_cast<uint8_t>(static_cast<int8_t>(vertical_wheel));
  report.horizontal_wheel =
      static_cast<uint8_t>(static_cast<int8_t>(horizontal_wheel));
  for (uint8_t button = 1; button <= 8; ++button) {
    if (buttons & (1u << (button - 1))) {
      report.buttons.insert(button);
    }
  }
  client.async_post_report(report);
}

void post_keyboard(client_t& client, unsigned modifiers, unsigned usage) {
  hid_report::keyboard_input report;
  for (unsigned bit = 0; bit < 8; ++bit) {
    if (modifiers & (1u << bit)) {
      report.modifiers.insert(static_cast<hid_report::modifier>(1u << bit));
    }
  }
  if (usage != 0) {
    report.keys.insert(static_cast<uint16_t>(usage));
  }
  client.async_post_report(report);
}

void handle_line(client_t& client, const std::string& line) {
  std::istringstream input(line);
  std::string kind;
  input >> kind;
  if (kind == "pointer") {
    int x = 0;
    int y = 0;
    unsigned buttons = 0;
    int vertical_wheel = 0;
    int horizontal_wheel = 0;
    if (input >> x >> y >> buttons >> vertical_wheel >> horizontal_wheel &&
        x >= -127 && x <= 127 && y >= -127 && y <= 127 &&
        vertical_wheel >= -127 && vertical_wheel <= 127 &&
        horizontal_wheel >= -127 && horizontal_wheel <= 127) {
      post_pointer(client, x, y, buttons, vertical_wheel, horizontal_wheel);
    }
  } else if (kind == "keyboard") {
    unsigned modifiers = 0;
    unsigned usage = 0;
    if (input >> modifiers >> usage && modifiers <= 255 && usage <= 0xffff) {
      post_keyboard(client, modifiers, usage);
    }
  }
}

int make_server() {
  std::filesystem::create_directories(
      std::filesystem::path(socket_path).parent_path());
  unlink(socket_path);

  const int fd = socket(AF_UNIX, SOCK_STREAM, 0);
  if (fd < 0) {
    throw std::system_error(errno, std::generic_category(), "socket");
  }

  sockaddr_un address{};
  address.sun_family = AF_UNIX;
  std::snprintf(address.sun_path, sizeof(address.sun_path), "%s", socket_path);
  address.sun_len =
      static_cast<uint8_t>(offsetof(sockaddr_un, sun_path) +
                           std::strlen(address.sun_path) + 1);
  if (bind(fd, reinterpret_cast<sockaddr*>(&address), address.sun_len) != 0 ||
      listen(fd, 4) != 0) {
    const int code = errno;
    close(fd);
    throw std::system_error(code, std::generic_category(), "bind/listen");
  }
  chmod(socket_path, 0666);
  return fd;
}
}  // namespace

int main(int argc, char** argv) {
  if (geteuid() != 0 || argc != 3 || std::string(argv[1]) != "--allow-uid") {
    std::cerr << "usage: sudo virtualhid_helper --allow-uid <uid>\n";
    return 64;
  }
  const uid_t allowed_uid = static_cast<uid_t>(std::strtoul(argv[2], nullptr, 10));
  std::signal(SIGINT, [](int) { exit_requested = true; });
  std::signal(SIGTERM, [](int) { exit_requested = true; });

  pqrs::dispatcher::extra::initialize_shared_dispatcher();
  auto client = std::make_unique<client_t>();
  std::atomic<bool> keyboard_ready(false);
  std::atomic<bool> pointing_ready(false);
  std::atomic<bool> failed(false);

  client->connected.connect([&] {
    pqrs::karabiner::driverkit::virtual_hid_device_service::
        virtual_hid_keyboard_parameters parameters;
    parameters.set_vendor_id(pqrs::hid::vendor_id::value_t(0x05ac));
    parameters.set_product_id(pqrs::hid::product_id::value_t(0x024f));
    client->async_virtual_hid_keyboard_initialize(parameters);
    client->async_virtual_hid_pointing_initialize();
  });
  client->connect_failed.connect([&](auto&& error) {
    std::cerr << "Karabiner connection failed: " << error << "\n";
    failed = true;
  });
  client->error_occurred.connect([&](auto&& error) {
    std::cerr << "Karabiner error: " << error << "\n";
    failed = true;
  });
  client->virtual_hid_keyboard_ready.connect(
      [&](bool value) { keyboard_ready = value; });
  client->virtual_hid_pointing_ready.connect(
      [&](bool value) { pointing_ready = value; });
  client->async_start();

  for (int i = 0;
       i < 100 && (!keyboard_ready || !pointing_ready) && !failed; ++i) {
    std::this_thread::sleep_for(std::chrono::milliseconds(50));
  }
  if (!keyboard_ready || !pointing_ready || failed) {
    std::cerr << "Karabiner virtual devices are not ready\n";
    client = nullptr;
    pqrs::dispatcher::extra::terminate_shared_dispatcher();
    return 2;
  }

  int server = -1;
  try {
    server = make_server();
  } catch (const std::exception& error) {
    std::cerr << error.what() << "\n";
    client = nullptr;
    pqrs::dispatcher::extra::terminate_shared_dispatcher();
    return 3;
  }

  std::cout << "SiriRemoteVibe VirtualHID helper ready\n";
  while (!exit_requested) {
    const int connection = accept(server, nullptr, nullptr);
    if (connection < 0) {
      if (errno == EINTR) continue;
      break;
    }

    uid_t peer_uid = 0;
    gid_t peer_gid = 0;
    if (getpeereid(connection, &peer_uid, &peer_gid) != 0 ||
        (peer_uid != allowed_uid && peer_uid != 0)) {
      close(connection);
      continue;
    }

    std::string pending;
    char buffer[1024];
    while (!exit_requested) {
      const ssize_t count = read(connection, buffer, sizeof(buffer));
      if (count <= 0) break;
      pending.append(buffer, static_cast<size_t>(count));
      size_t newline = 0;
      while ((newline = pending.find('\n')) != std::string::npos) {
        handle_line(*client, pending.substr(0, newline));
        pending.erase(0, newline + 1);
      }
    }
    close(connection);
    post_keyboard(*client, 0, 0);
    post_pointer(*client, 0, 0, 0, 0, 0);
  }

  close(server);
  unlink(socket_path);
  client = nullptr;
  pqrs::dispatcher::extra::terminate_shared_dispatcher();
  return 0;
}
