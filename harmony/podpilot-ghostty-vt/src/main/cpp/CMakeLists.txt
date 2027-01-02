cmake_minimum_required(VERSION 3.16)
project(podpilot_ghostty_vt LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

add_definitions(-DLOG_DOMAIN=0x0001)

find_library(hilog-lib hilog_ndk.z)
find_library(ace-lib ace_ndk.z)
find_library(napi-lib ace_napi.z)
find_library(native-window-lib native_window)
find_library(native-buffer-lib native_buffer)
find_library(native-fence-lib native_fence)
find_library(native-drawing-lib native_drawing)
find_library(native-vsync-lib native_vsync)
find_library(inputmethod-lib ohinputmethod)

set(GHOSTTY_VT_ARCHIVE "${CMAKE_CURRENT_SOURCE_DIR}/../../../prebuilt/${OHOS_ARCH}/libghostty_vt.a")
if(NOT EXISTS "${GHOSTTY_VT_ARCHIVE}")
    message(FATAL_ERROR
        "libghostty_vt.a not found at ${GHOSTTY_VT_ARCHIVE}\n"
        "Run: node harmony/scripts/build-libghostty-vt.mjs\n"
        "Pinned upstream: ghostty-org/ghostty @ vt-1.1.0")
endif()

add_library(ghostty_vt_static STATIC IMPORTED)
set_target_properties(ghostty_vt_static PROPERTIES
    IMPORTED_LOCATION "${GHOSTTY_VT_ARCHIVE}"
)

add_library(podpilot_ghostty_vt SHARED
    ghostty_vt_session.cpp
    podpilot_ghostty_napi.cpp
    renderer/native_drawing_dirty_renderer.cpp
)

target_include_directories(podpilot_ghostty_vt PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}
    ${CMAKE_CURRENT_SOURCE_DIR}/renderer
    ${CMAKE_CURRENT_SOURCE_DIR}/../../../prebuilt/${OHOS_ARCH}/include
)

target_compile_options(podpilot_ghostty_vt PRIVATE -O2 -fstack-protector-strong -D_FORTIFY_SOURCE=2)
target_link_options(podpilot_ghostty_vt PRIVATE -Wl,-z,relro,-z,now)

target_link_libraries(podpilot_ghostty_vt PUBLIC
    ghostty_vt_static
    ${hilog-lib}
    ${ace-lib}
    ${napi-lib}
    ${native-window-lib}
    ${native-buffer-lib}
    ${native-fence-lib}
    ${native-drawing-lib}
    ${native-vsync-lib}
    ${inputmethod-lib}
)
