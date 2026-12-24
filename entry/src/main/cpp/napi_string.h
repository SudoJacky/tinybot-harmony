#pragma once
#include "napi/native_api.h"
#include <string>

namespace tinybot {
inline bool ReadString(napi_env env, napi_value value, size_t limit, std::string &out)
{
    size_t length = 0;
    if (napi_get_value_string_utf8(env, value, nullptr, 0, &length) != napi_ok || length > limit) { return false; }
    out.resize(length + 1);
    size_t copied = 0;
    if (napi_get_value_string_utf8(env, value, &out[0], out.size(), &copied) != napi_ok || copied != length) { return false; }
    out.resize(length);
    return true;
}
}
