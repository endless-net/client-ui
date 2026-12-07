# Project-level configuration.
cmake_minimum_required(VERSION 3.14)
project(endlessnet_client_ui LANGUAGES CXX)

# The name of the executable created for the application. Change this to change
# the on-disk name of your application.
set(BINARY_NAME "endlessnet_client_ui")

# Explicitly opt in to modern CMake behaviors to avoid warnings with recent
# versions of CMake.
cmake_policy(VERSION 3.14...3.25)

# Define build configuration option.
get_property(IS_MULTICONFIG GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
if(IS_MULTICONFIG)
  set(CMAKE_CONFIGURATION_TYPES "Debug;Profile;Release"
    CACHE STRING "" FORCE)
else()
  if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE "Debug" CACHE
      STRING "Flutter build mode" FORCE)
    set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
      "Debug" "Profile" "Release")
  endif()
endif()
# Define settings for the Profile build mode.
set(CMAKE_EXE_LINKER_FLAGS_PROFILE "${CMAKE_EXE_LINKER_FLAGS_RELEASE}")
set(CMAKE_SHARED_LINKER_FLAGS_PROFILE "${CMAKE_SHARED_LINKER_FLAGS_RELEASE}")
set(CMAKE_C_FLAGS_PROFILE "${CMAKE_C_FLAGS_RELEASE}")
set(CMAKE_CXX_FLAGS_PROFILE "${CMAKE_CXX_FLAGS_RELEASE}")

# Use Unicode for all projects.
add_definitions(-DUNICODE -D_UNICODE)

# Compilation settings that should be applied to most targets.
#
# Be cautious about adding new options here, as plugins use this function by
# default. In most cases, you should add new options to specific targets instead
# of modifying this function.
function(APPLY_STANDARD_SETTINGS TARGET)
  target_compile_features(${TARGET} PUBLIC cxx_std_17)
  target_compile_options(${TARGET} PRIVATE /W4 /WX /wd"4100")
  target_compile_options(${TARGET} PRIVATE /EHsc)
  target_compile_definitions(${TARGET} PRIVATE "_HAS_EXCEPTIONS=0")
  target_compile_definitions(${TARGET} PRIVATE "$<$<CONFIG:Debug>:_DEBUG>")
endfunction()

# Flutter library and tool build rules.
set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

# Application build; see runner/CMakeLists.txt.
add_subdirectory("../native/windows" "native_pipe")
add_subdirectory("runner")
target_link_libraries(${BINARY_NAME} PRIVATE endlessnet_windows_pipe)

# FreeRDP and its TLS dependencies are compiled for the same Windows CPU as
# the Flutter runner. The user-mode DLL receives bytes from the local Client.
if(NOT CMAKE_SIZEOF_VOID_P EQUAL 8 OR NOT CMAKE_GENERATOR_PLATFORM STREQUAL "x64")
  message(FATAL_ERROR "Remote desktop requires Windows x64")
endif()
set(RDP_BUILD "${CMAKE_BINARY_DIR}/rdp")
set(RDP_STAGE "${RDP_BUILD}/stage")
add_custom_command(OUTPUT "${RDP_BUILD}/ready"
  COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
    "${CMAKE_CURRENT_SOURCE_DIR}/build-freerdp.ps1" -BuildRoot "${RDP_BUILD}"
    -Generator "${CMAKE_GENERATOR}"
  COMMAND ${CMAKE_COMMAND} -E touch "${RDP_BUILD}/ready"
  DEPENDS build-freerdp.ps1 vcpkg.json VERBATIM)
add_custom_target(remote_desktop_dependencies DEPENDS "${RDP_BUILD}/ready")
add_library(endlessnet_rdp SHARED ../native/windows/rdp_bridge.cpp ../native/windows/rdp_certificate.cpp)
add_dependencies(endlessnet_rdp remote_desktop_dependencies)
target_compile_features(endlessnet_rdp PRIVATE cxx_std_17)
target_compile_definitions(endlessnet_rdp PRIVATE WIN32_LEAN_AND_MEAN NOMINMAX)
target_include_directories(endlessnet_rdp PRIVATE "${RDP_STAGE}/include/freerdp3" "${RDP_STAGE}/include/winpr3")
target_link_libraries(endlessnet_rdp PRIVATE "${RDP_STAGE}/lib/freerdp3.lib" "${RDP_STAGE}/lib/winpr3.lib" crypt32 bcrypt)
add_dependencies(${BINARY_NAME} endlessnet_rdp)


# Generated plugin build rules, which manage building the plugins and adding
# them to the application.
include(flutter/generated_plugins.cmake)


# === Installation ===
# Support files are copied into place next to the executable, so that it can
# run in place. This is done instead of making a separate bundle (as on Linux)
# so that building and running from within Visual Studio will work.
set(BUILD_BUNDLE_DIR "$<TARGET_FILE_DIR:${BINARY_NAME}>")
# Make the "install" step default, as it's required to run.
set(CMAKE_VS_INCLUDE_INSTALL_TO_DEFAULT_BUILD 1)
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "..." FORCE)
endif()

set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}")

install(TARGETS endlessnet_windows_pipe RUNTIME DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)
install(TARGETS endlessnet_rdp RUNTIME DESTINATION "${INSTALL_BUNDLE_LIB_DIR}" COMPONENT Runtime)
install(DIRECTORY "${RDP_STAGE}/bin/" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime FILES_MATCHING PATTERN "*.dll")
install(DIRECTORY "${RDP_STAGE}/licenses/" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}/licenses/rdp" COMPONENT Runtime)
install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/../native/windows/mcp/LICENSE"
  DESTINATION "${INSTALL_BUNDLE_LIB_DIR}" RENAME "ServerDeck-MCP-LICENSE.txt"
  COMPONENT Runtime)

install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/install-update.ps1"
  "${CMAKE_CURRENT_SOURCE_DIR}/release-signature.ps1"
  "${CMAKE_CURRENT_SOURCE_DIR}/update-worker.ps1"
  "${CMAKE_CURRENT_SOURCE_DIR}/update-policy.ps1"
  "${CMAKE_CURRENT_SOURCE_DIR}/update-finalize.ps1"
  DESTINATION "${CMAKE_INSTALL_PREFIX}" COMPONENT Runtime)

install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

if(PLUGIN_BUNDLED_LIBRARIES)
  install(FILES "${PLUGIN_BUNDLED_LIBRARIES}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()

# Copy the native assets provided by the build.dart from all packages.
set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/windows/")
install(DIRECTORY "${NATIVE_ASSETS_DIR}"
   DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
   COMPONENT Runtime)

# Fully re-copy the assets directory on each build to avoid having stale files
# from a previous install.
set(FLUTTER_ASSET_DIR_NAME "flutter_assets")
install(CODE "
  file(REMOVE_RECURSE \"${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}\")
  " COMPONENT Runtime)
install(DIRECTORY "${PROJECT_BUILD_DIR}/${FLUTTER_ASSET_DIR_NAME}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)

# Install the AOT library on non-Debug builds only.
install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  CONFIGURATIONS Profile;Release
  COMPONENT Runtime)
