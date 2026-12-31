cmake_minimum_required(VERSION 3.14)
set(PROJECT_NAME "yfcm_native")
project(${PROJECT_NAME} LANGUAGES CXX)
cmake_policy(VERSION 3.14...3.25)
set(PLUGIN_NAME "yfcm_native_plugin")

include("../cargokit/cmake/cargokit.cmake")

add_library(${PLUGIN_NAME} SHARED
  "yfcm_native_plugin.cpp"
  "webcam.cpp"
  "hands.cpp"
  "opener.cpp"
  "film.cpp"
  "desk.cpp"
  "roll_doors.cpp"
  "around.cpp"
  "ears.cpp"
  "main_thread.cpp"
  "words.cpp"
)
apply_standard_settings(${PLUGIN_NAME})
set_target_properties(${PLUGIN_NAME} PROPERTIES CXX_VISIBILITY_PRESET hidden)
# std::any in the messages of Flutter does not link without exceptions.
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL "_HAS_EXCEPTIONS=1" NOMINMAX WIN32_LEAN_AND_MEAN)
# The headers of the system warn in a few places. That must not stop a build.
target_compile_options(${PLUGIN_NAME} PRIVATE /WX- /utf-8)
target_include_directories(${PLUGIN_NAME} INTERFACE "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_include_directories(${PLUGIN_NAME} PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/include" "${CMAKE_CURRENT_SOURCE_DIR}/..")
target_link_libraries(${PLUGIN_NAME} PRIVATE
  flutter flutter_wrapper_plugin
  mf.lib mfplat.lib mfreadwrite.lib mfuuid.lib strmiids.lib
  windowscodecs.lib ole32.lib oleaut32.lib shell32.lib user32.lib gdi32.lib propsys.lib shlwapi.lib psapi.lib sapi.lib
)

# The last word is a symbol that the linker must find in the library.
apply_cargokit(${PLUGIN_NAME} ../../../../../../rust/bridge rust_lib_yfcm yfcm_live_tell)

set(yfcm_native_bundled_libraries "${${PLUGIN_NAME}_cargokit_lib}" PARENT_SCOPE)
