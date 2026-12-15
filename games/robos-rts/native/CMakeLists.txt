cmake_minimum_required(VERSION 3.20)
project(starfall_native LANGUAGES CXX)

add_library(starfall_crowd STATIC src/crowd_grid.cpp)
target_include_directories(starfall_crowd PUBLIC include)
target_compile_features(starfall_crowd PUBLIC cxx_std_17)
set_target_properties(starfall_crowd PROPERTIES POSITION_INDEPENDENT_CODE ON)
if(MSVC)
    target_compile_options(starfall_crowd PRIVATE /fp:strict)
elseif(CMAKE_CXX_COMPILER_ID MATCHES "GNU|Clang")
    target_compile_options(starfall_crowd PRIVATE -ffp-contract=off)
endif()

include(CTest)
if(BUILD_TESTING)
    add_executable(crowd_grid_test tests/crowd_grid_test.cpp)
    target_link_libraries(crowd_grid_test PRIVATE starfall_crowd)
    add_test(NAME crowd_grid COMMAND crowd_grid_test)

    add_executable(crowd_grid_benchmark tests/crowd_grid_benchmark.cpp)
    target_link_libraries(crowd_grid_benchmark PRIVATE starfall_crowd)
endif()

set(GODOT_CPP_DIR "" CACHE PATH "Godot 4.3 godot-cpp checkout")
set(GODOT_EXECUTABLE "" CACHE FILEPATH "Godot console executable for bridge parity test")
if(GODOT_CPP_DIR)
    add_subdirectory("${GODOT_CPP_DIR}" godot-cpp EXCLUDE_FROM_ALL)
    add_library(starfall_native SHARED godot/crowd_binding.cpp)
    target_link_libraries(starfall_native PRIVATE starfall_crowd godot::cpp)
    string(TOLOWER "${CMAKE_SYSTEM_NAME}" godot_platform)
    if(APPLE)
        set(godot_platform macos)
    endif()
    file(GENERATE OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/$<CONFIG>/starfall_native.gdextension" CONTENT
"[configuration]
entry_symbol = \"starfall_native_init\"
compatibility_minimum = \"4.3\"

[libraries]
${godot_platform} = \"./$<TARGET_FILE_NAME:starfall_native>\"
")
    set_target_properties(starfall_native PROPERTIES
        RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/$<CONFIG>"
        LIBRARY_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/$<CONFIG>")
    if(BUILD_TESTING AND GODOT_EXECUTABLE)
        add_test(NAME crowd_godot_parity COMMAND "${GODOT_EXECUTABLE}"
            --headless --path "${CMAKE_CURRENT_SOURCE_DIR}/.."
            --script "${CMAKE_CURRENT_SOURCE_DIR}/godot/parity.gd"
            -- "${CMAKE_CURRENT_BINARY_DIR}/$<CONFIG>/starfall_native.gdextension")
        set_tests_properties(crowd_godot_parity PROPERTIES
            TIMEOUT 30 FAIL_REGULAR_EXPRESSION "SCRIPT ERROR;ERROR:")
    endif()
endif()
