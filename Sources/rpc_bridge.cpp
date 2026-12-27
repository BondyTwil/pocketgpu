// Minimal thread-safe log ring buffer + TCP log server over Ethernet (no llama.cpp dependency).
#include "rpc_bridge.h"

#include <arpa/inet.h>
#include <netinet/in.h>
#include <os/log.h>
#include <sys/socket.h>
#include <unistd.h>

#include <algorithm>
#include <cstring>
#include <mutex>
#include <string>

static std::mutex g_mu;
static std::string g_log;

static int copy_out(const std::string & s, char * buf, int len) {
    if (len <= 0) return 0;
    const size_t n = std::min(s.size(), (size_t) len - 1);
    memcpy(buf, s.data() + (s.size() - n), n);
    buf[n] = 0;
    return (int) n;
}

extern "C" void rpc_bridge_log_line(const char * text) {
    if (!text) return;
    os_log(OS_LOG_DEFAULT, "vk: %{public}s", text);
    std::lock_guard<std::mutex> lk(g_mu);
    g_log += text;
    if (g_log.size() > 24000) g_log.erase(0, g_log.size() - 16000);
}

extern "C" int rpc_bridge_log(char * buf, int len) {
    std::lock_guard<std::mutex> lk(g_mu);
    return copy_out(g_log, buf, len);
}

extern "C" void rpc_bridge_serve_log(int port) {
    int ls = socket(AF_INET, SOCK_STREAM, 0);
    if (ls < 0) return;
    int one = 1;
    setsockopt(ls, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    sockaddr_in a{};
    a.sin_family = AF_INET;
    a.sin_port = htons((uint16_t) port);
    a.sin_addr.s_addr = htonl(INADDR_ANY);
    if (bind(ls, (sockaddr *) &a, sizeof a) != 0 || listen(ls, 4) != 0) {
        close(ls);
        return;
    }
    for (;;) {
        int c = accept(ls, nullptr, nullptr);
        if (c < 0) continue;
        setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
        std::string copy;
        {
            std::lock_guard<std::mutex> lk(g_mu);
            copy = g_log;
        }
        for (size_t at = 0; at < copy.size();) {
            ssize_t k = send(c, copy.data() + at, copy.size() - at, 0);
            if (k <= 0) break;
            at += (size_t) k;
        }
        close(c);
    }
}
