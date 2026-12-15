foreach(backend IN ITEMS script batch)
    set(native_args "")
    if(backend STREQUAL "batch")
        set(native_args --native-movement "${EXTENSION_MANIFEST}")
    endif()
    execute_process(
        COMMAND "${GODOT_EXECUTABLE}" --headless --path "${GAME_DIR}"
            --script res://tests/e2e/coop_supply_benchmark.gd --
            200 --cross-map --fixed-crossing ${native_args}
        RESULT_VARIABLE status
        OUTPUT_VARIABLE output
        ERROR_VARIABLE errors
        TIMEOUT 100
    )
    if(NOT status STREQUAL "0" OR errors MATCHES "SCRIPT ERROR|ERROR:")
        message(FATAL_ERROR "${backend} crossing failed (${status})\n${output}\n${errors}")
    endif()
    string(REGEX MATCHALL "\"positions\":\"[0-9a-f]+\",\"state\":\"[0-9a-f]+\",\"tick\":[0-9]+"
        ${backend}_snapshots "${output}")
    list(LENGTH ${backend}_snapshots checkpoints)
    if(NOT checkpoints EQUAL 6)
        message(FATAL_ERROR "Expected six ${backend} checkpoints\n${output}")
    endif()
    if(backend STREQUAL "batch")
        string(REGEX MATCHALL "\"native_ticks\":[0-9]+" counters "${output}")
        list(GET counters -1 counter)
        string(REGEX REPLACE "^.*:" "" native_ticks "${counter}")
        if(native_ticks LESS 4500)
            message(FATAL_ERROR "The native path handled only ${native_ticks} crossing ticks\n${output}")
        endif()
    endif()
endforeach()

if(NOT script_snapshots STREQUAL batch_snapshots)
    message(FATAL_ERROR "Fixed-tick movement mismatch\nGDScript: ${script_snapshots}\nC++: ${batch_snapshots}")
endif()
message(STATUS "The C++ batch matched exact unit positions and simulation state at all six crossing checkpoints")
