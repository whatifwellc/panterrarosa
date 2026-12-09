cmake_minimum_required(VERSION 3.22)

# dvlcore: the save-editing core for the macOS editor.
# It embeds DevilutionX (vendor/devilutionx) as a subproject and links its engine
# library, so every format and item rule comes from DevilutionX's own code.
project(dvlcore LANGUAGES C CXX)

set(DVL_VENDOR_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../vendor/devilutionx" CACHE PATH "DevilutionX source")

# DevilutionX options: no networking (avoids libsodium/asio/zerotier), no Discord,
# SDL2 from the system (Homebrew), tests on so its GoogleTest targets exist.
set(NONET ON CACHE BOOL "" FORCE)
# The editor never plays sound: leaving it out also drops SDL_audiolib (LGPL) from the binary.
set(NOSOUND ON CACHE BOOL "" FORCE)
set(DISCORD_INTEGRATION OFF CACHE BOOL "" FORCE)
set(BUILD_TESTING ON CACHE BOOL "" FORCE)
set(DISABLE_LTO ON CACHE BOOL "" FORCE)
set(DEVILUTIONX_SYSTEM_GOOGLETEST OFF CACHE BOOL "" FORCE)
# Not in Homebrew here: build from source into the build folder (no system install).
set(DEVILUTIONX_SYSTEM_SDL_IMAGE OFF CACHE BOOL "" FORCE)
set(DEVILUTIONX_SYSTEM_SDL_AUDIOLIB OFF CACHE BOOL "" FORCE)
set(DEVILUTIONX_SYSTEM_BENCHMARK OFF CACHE BOOL "" FORCE)

add_subdirectory("${DVL_VENDOR_DIR}" devilutionx EXCLUDE_FROM_ALL)

add_library(dvlcore SHARED
  src/api.cpp
  src/archive.cpp
  src/engine.cpp
  src/items.cpp
)
target_include_directories(dvlcore PUBLIC include PRIVATE src)
# DevilutionX links its object libraries with its own helper; resolved at the end of this file.
target_link_dependencies(dvlcore PRIVATE libdevilutionx)
target_compile_features(dvlcore PRIVATE cxx_std_23)
set_target_properties(dvlcore PROPERTIES
  CXX_VISIBILITY_PRESET hidden
  VISIBILITY_INLINES_HIDDEN ON
  INSTALL_NAME_DIR "@rpath"
  BUILD_WITH_INSTALL_NAME_DIR ON)
target_compile_definitions(dvlcore PRIVATE DVLCORE_BUILDING
  DVL_DEFAULT_ASSETS="${DVL_VENDOR_DIR}/assets/")

# Tests use the C API only. Linking the engine again would give the tests a second,
# separate copy of its global state.
add_executable(dvlcore_tests
  tests/test_main.cpp
  tests/codec_archive_test.cpp
  tests/hero_test.cpp
  tests/items_test.cpp
)
target_link_libraries(dvlcore_tests PRIVATE dvlcore GTest::gtest)
target_compile_features(dvlcore_tests PRIVATE cxx_std_23)
# DevilutionX turns RTTI off for NONET builds (DEVILUTIONX_DISABLE_RTTI), GoogleTest included.
target_compile_options(dvlcore_tests PRIVATE $<$<BOOL:${DEVILUTIONX_DISABLE_RTTI}>:-fno-rtti>)
target_compile_definitions(dvlcore_tests PRIVATE
  DVL_FIXTURES="${DVL_VENDOR_DIR}/test/fixtures/"
  DVLCORE_FIXTURES="${CMAKE_CURRENT_SOURCE_DIR}/tests/fixtures/"
  DVL_DEFAULT_ASSETS="${DVL_VENDOR_DIR}/assets/")

resolve_target_link_dependencies()

include(GoogleTest)
gtest_discover_tests(dvlcore_tests DISCOVERY_TIMEOUT 60)
