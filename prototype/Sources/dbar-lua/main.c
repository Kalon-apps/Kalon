// Runs one extension: dbar-lua SCRIPT. It prints what to show, one JSON line at a time, and reads clicks from standard input.
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include "lauxlib.h"
#include "lualib.h"
#include "prelude.h"

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC_RAW, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static int l_now(lua_State *L) { lua_pushnumber(L, now()); return 1; }

// Sleeps until a line arrives (returns it), the time is up (nil), or the bar has gone (false).
static int l_wait(lua_State *L) {
    static char buffer[65536]; static size_t used = 0;
    double seconds = luaL_checknumber(L, 1);
    for (;;) {
        char *end = memchr(buffer, '\n', used);
        if (end) {
            size_t n = (size_t)(end - buffer); lua_pushlstring(L, buffer, n);
            used -= n + 1; memmove(buffer, end + 1, used); return 1;
        }
        struct pollfd p = { .fd = 0, .events = POLLIN };
        int ms = seconds < 0 ? -1 : seconds > 86400 ? 86400000 : (int)(seconds * 1000) + 1;
        if (poll(&p, 1, ms) <= 0) { lua_pushnil(L); return 1; }
        ssize_t got = used < sizeof buffer ? read(0, buffer + used, sizeof buffer - used) : 0;
        if (got <= 0) { lua_pushboolean(L, 0); return 1; }
        used += (size_t)got;
    }
}

int main(int argc, char **argv) {
    if (argc < 2) return 64;
    lua_State *L = luaL_newstate(); luaL_openlibs(L);
    lua_register(L, "__now", l_now); lua_register(L, "__wait", l_wait);
    if (luaL_loadbuffer(L, (const char *)prelude_lua, prelude_lua_len, "=dbar") || lua_pcall(L, 0, 0, 0)
        || luaL_dofile(L, argv[1]) || (lua_getglobal(L, "__run"), lua_pcall(L, 0, 0, 0))) {
        fprintf(stderr, "%s\n", lua_tostring(L, -1)); return 1;
    }
    return 0;
}
