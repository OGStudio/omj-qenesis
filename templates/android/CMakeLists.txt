cmake_minimum_required(VERSION 3.22)

project(QenesisAndroidApp C CXX)

set(QENESIS_HLC_DIR "" CACHE PATH "Directory holding the HL/C translation (main.c, hlc.json)")
set(QENESIS_HL_DIR "" CACHE PATH "HashLink source tree (vendor/hashlink)")
set(QENESIS_SDL3_DIR "" CACHE PATH "Install prefix of SDL3 built as a static library for this ABI")
set(QENESIS_OPENAL_DIR "" CACHE PATH "Install prefix of OpenAL Soft built as a shared library for this ABI")
set(QENESIS_UV_STUB "" CACHE FILEPATH "C file with the hl.uv natives stubbed (templates/mobile/hlc_uv_stub.c)")
set(QENESIS_LOG_TAG "Qenesis" CACHE STRING "logcat tag of the program's standard output and error")

foreach(required QENESIS_HLC_DIR QENESIS_HL_DIR QENESIS_SDL3_DIR QENESIS_OPENAL_DIR QENESIS_UV_STUB)
	if(NOT EXISTS "${${required}}")
		message(FATAL_ERROR "${required} must name an existing path, got '${${required}}'")
	endif()
endforeach()

set(HL "${QENESIS_HL_DIR}")
set(HL_INC "${HL}/include")

add_compile_definitions(LIBHL_STATIC)
# Haxe Int arithmetic wraps at 32 bits and HL/C emits it as plain C int arithmetic, where signed
# overflow is undefined: without -fwrapv an optimized build miscompiles hashes and PRNGs.
add_compile_options(-fwrapv)
# HL/C at -O0 cannot synthesize audio in real time on a phone: Debug keeps its symbols but optimizes.
add_compile_options($<$<CONFIG:Debug>:-O2>)

file(GLOB HL_PCRE_SOURCES "${HL_INC}/pcre/pcre2_*.c")
list(FILTER HL_PCRE_SOURCES EXCLUDE REGEX "pcre2_(jit_match|jit_misc|ucptables|fuzzsupport|dftables|printint)\\.c$")

add_library(hl STATIC
	${HL}/src/gc.c
	${HL}/src/std/array.c
	${HL}/src/std/buffer.c
	${HL}/src/std/bytes.c
	${HL}/src/std/cast.c
	${HL}/src/std/date.c
	${HL}/src/std/debug.c
	${HL}/src/std/error.c
	${HL}/src/std/file.c
	${HL}/src/std/fun.c
	${HL}/src/std/maps.c
	${HL}/src/std/math.c
	${HL}/src/std/obj.c
	${HL}/src/std/random.c
	${HL}/src/std/regexp.c
	${HL}/src/std/socket.c
	${HL}/src/std/string.c
	${HL}/src/std/sys.c
	${HL}/src/std/track.c
	${HL}/src/std/types.c
	${HL}/src/std/ucs2.c
	${HL}/src/std/thread.c
	${HL}/src/std/process.c
	${HL_PCRE_SOURCES}
)
target_include_directories(hl PUBLIC ${HL}/src PRIVATE ${HL_INC}/pcre ${HL_INC})
target_compile_definitions(hl PRIVATE HAVE_CONFIG_H PCRE2_STATIC PCRE2_CODE_UNIT_WIDTH=16)
target_compile_options(hl PRIVATE -Wno-everything)

set(JPEG_SOURCES
	jaricom.c jcapimin.c jcapistd.c jcarith.c jccoefct.c jccolor.c jcdctmgr.c jchuff.c jcinit.c
	jcmainct.c jcmarker.c jcmaster.c jcomapi.c jcparam.c jcphuff.c jcprepct.c jcsample.c jctrans.c
	jdapimin.c jdapistd.c jdarith.c jdatadst-tj.c jdatadst.c jdatasrc-tj.c jdatasrc.c jdcoefct.c
	jdcolor.c jddctmgr.c jdhuff.c jdinput.c jdmainct.c jdmarker.c jdmaster.c jdmerge.c jdphuff.c
	jdpostct.c jdsample.c jdtrans.c jerror.c jfdctflt.c jfdctfst.c jfdctint.c jidctflt.c jidctfst.c
	jidctint.c jidctred.c jmemmgr.c jmemnobs.c jquant1.c jquant2.c jsimd_none.c jutils.c transupp.c
	turbojpeg.c
)
list(TRANSFORM JPEG_SOURCES PREPEND "${HL_INC}/turbojpeg/")
set_source_files_properties(${JPEG_SOURCES} PROPERTIES COMPILE_DEFINITIONS "SIZEOF_SIZE_T=${CMAKE_SIZEOF_VOID_P}")

set(PNG_SOURCES png.c pngerror.c pngget.c pngmem.c pngpread.c pngread.c pngrio.c pngrtran.c pngrutil.c
	pngset.c pngtrans.c pngwio.c pngwrite.c pngwtran.c pngwutil.c)
list(TRANSFORM PNG_SOURCES PREPEND "${HL_INC}/png/")
set_source_files_properties(${PNG_SOURCES} PROPERTIES COMPILE_OPTIONS "-include;math.h" COMPILE_DEFINITIONS "PNG_ARM_NEON_OPT=0")

set(VORBIS_SOURCES bitrate.c bitwise.c block.c codebook.c envelope.c floor0.c floor1.c framing.c info.c
	lookup.c lpc.c lsp.c mapping0.c mdct.c psy.c registry.c res0.c sharedbook.c smallft.c synthesis.c
	vorbisfile.c window.c)
list(TRANSFORM VORBIS_SOURCES PREPEND "${HL_INC}/vorbis/")

file(GLOB MESHOPTIMIZER_SOURCES "${HL_INC}/meshoptimizer/*.cpp")

add_library(hlnatives STATIC
	${HL}/libs/fmt/fmt.c
	${HL}/libs/fmt/sha1.c
	${HL}/libs/fmt/dxt.c
	${HL}/libs/fmt/mikkt.c
	${HL_INC}/mikktspace/mikktspace.c
	${JPEG_SOURCES}
	${PNG_SOURCES}
	${VORBIS_SOURCES}
	${HL}/libs/sdl/sdl.c
	${HL}/libs/sdl/gl.c
	${HL}/libs/openal/openal.c
	${HL}/libs/heaps/mikkt.c
	${HL}/libs/heaps/meshoptimizer.cpp
	${HL}/libs/heaps/vhacd.cpp
	${MESHOPTIMIZER_SOURCES}
	${HL}/libs/ui/ui_stub.c
	${QENESIS_UV_STUB}
)
target_include_directories(hlnatives PRIVATE
	${HL_INC}/png ${HL_INC}/turbojpeg ${HL_INC}/vorbis ${HL_INC}/minimp3 ${HL_INC}/mikktspace
	${HL_INC}/meshoptimizer ${HL_INC}/vhacd
	${QENESIS_SDL3_DIR}/include ${QENESIS_OPENAL_DIR}/include
)
target_compile_options(hlnatives PRIVATE -Wno-everything)
target_link_libraries(hlnatives PUBLIC hl)

add_library(main SHARED ${QENESIS_HLC_DIR}/main.c ${CMAKE_CURRENT_SOURCE_DIR}/hlc_android_log.c
	${CMAKE_CURRENT_SOURCE_DIR}/qenesis_android_share.c)
target_include_directories(main PRIVATE ${QENESIS_HLC_DIR} ${QENESIS_SDL3_DIR}/include)
target_compile_options(main PRIVATE -Wno-everything)
target_compile_definitions(main PRIVATE HLC_SDL_MAIN QENESIS_LOG_TAG="${QENESIS_LOG_TAG}")
target_link_libraries(main PRIVATE
	-Wl,--whole-archive ${QENESIS_SDL3_DIR}/lib/libSDL3.a -Wl,--no-whole-archive
	hlnatives hl
	${QENESIS_OPENAL_DIR}/lib/libopenal.so
	GLESv3 EGL OpenSLES android log m dl z
)
target_link_options(main PRIVATE -Wl,--no-undefined -Wl,-z,max-page-size=16384)
set_target_properties(main PROPERTIES LINKER_LANGUAGE CXX)
