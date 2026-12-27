cmake_minimum_required(VERSION 3.5.0)
project(tsnet_napi)

set(NATIVERENDER_ROOT_PATH ${CMAKE_CURRENT_SOURCE_DIR})
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

include_directories(
    ${NATIVERENDER_ROOT_PATH}
    ${NATIVERENDER_ROOT_PATH}/include
)

add_library(tsnet_napi SHARED tsnet_napi.cpp)
target_compile_options(tsnet_napi PRIVATE -fstack-protector-strong -D_FORTIFY_SOURCE=2)
target_link_options(tsnet_napi PRIVATE -Wl,-z,relro,-z,now)
target_link_libraries(tsnet_napi PUBLIC ace_napi.z hilog_ndk.z dl)
