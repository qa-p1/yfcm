cmake_minimum_required(VERSION 3.13)
set(PROJECT_NAME "yfcm_native")
project(${PROJECT_NAME} LANGUAGES CXX)
cmake_policy(SET CMP0079 NEW)
set(PLUGIN_NAME "yfcm_native_plugin")

include("../cargokit/cmake/cargokit.cmake")

add_library(${PLUGIN_NAME} SHARED "yfcm_native_plugin.cc" "photos.cc" "webcam.cc" "hands.cc" "desk.cc" "opener.cc" "film.cc")
apply_standard_settings(${PLUGIN_NAME})
# The settings of an app of Flutter say 14.
target_compile_features(${PLUGIN_NAME} PRIVATE cxx_std_17)
set_target_properties(${PLUGIN_NAME} PROPERTIES
  CXX_VISIBILITY_PRESET hidden
  # The Rust library lies beside this one. Otherwise it would be looked for in the folder of the build, which only the
  # machine has that made it.
  BUILD_WITH_INSTALL_RPATH ON
  INSTALL_RPATH "$ORIGIN"
)
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL)
target_include_directories(${PLUGIN_NAME} INTERFACE "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_include_directories(${PLUGIN_NAME} PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/include" "${CMAKE_CURRENT_SOURCE_DIR}/..")
target_link_libraries(${PLUGIN_NAME} PRIVATE flutter PkgConfig::GTK ${CMAKE_DL_LIBS})

apply_cargokit(${PLUGIN_NAME} ../../rust/bridge rust_lib_yfcm "")

set(yfcm_native_bundled_libraries "${${PLUGIN_NAME}_cargokit_lib}" PARENT_SCOPE)
