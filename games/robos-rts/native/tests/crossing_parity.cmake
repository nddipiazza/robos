set(backends script batch)
if(INCLUDE_MANAGED)
    list(APPEND backends managed managed_packed managed_dictionary_copy)
endif()

foreach(backend IN LISTS backends)
    set(backend_args "")
    set(backend_timeout 100)
    if(backend STREQUAL "batch")
        set(backend_args --native-movement "${EXTENSION_MANIFEST}")
    elseif(backend STREQUAL "managed")
        set(backend_args --managed-movement)
    elseif(backend STREQUAL "managed_packed")
        set(backend_args --managed-packed-movement)
    elseif(backend STREQUAL "managed_dictionary_copy")
        set(backend_args --managed-dictionary-copy)
        set(backend_timeout 240)
    endif()
    execute_process(
        COMMAND "${GODOT_EXECUTABLE}" --headless --path "${GAME_DIR}"
            --script res://tests/e2e/coop_supply_benchmark.gd --
            200 --cross-map --fixed-crossing ${backend_args}
        RESULT_VARIABLE status
        OUTPUT_VARIABLE output
        ERROR_VARIABLE errors
        TIMEOUT ${backend_timeout}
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
    if(NOT backend STREQUAL "script")
        string(REGEX MATCHALL "\"native_ticks\":[0-9]+" counters "${output}")
        list(GET counters -1 counter)
        string(REGEX REPLACE "^.*:" "" native_ticks "${counter}")
        if(native_ticks LESS 4500)
            message(FATAL_ERROR "The ${backend} path handled only ${native_ticks} crossing ticks\n${output}")
        endif()
        if(NOT script_snapshots STREQUAL "${${backend}_snapshots}")
            message(FATAL_ERROR "Fixed-tick movement mismatch\nGDScript: ${script_snapshots}\n${backend}: ${${backend}_snapshots}")
        endif()
        message(STATUS "${backend} matched exact GDScript positions and simulation state at all six crossing checkpoints")
    endif()
endforeach()
