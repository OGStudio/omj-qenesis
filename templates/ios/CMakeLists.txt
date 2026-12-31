cmake_minimum_required(VERSION 3.24)

project(QenesisIOSApp C CXX OBJC)

set(QENESIS_APP_NAME "QenesisApp" CACHE STRING "Executable and bundle name")
set(QENESIS_DISPLAY_NAME "Qenesis" CACHE STRING "Name shown under the app icon")
set(QENESIS_BUNDLE_ID "com.example.qenesis" CACHE STRING "CFBundleIdentifier")
set(QENESIS_TEAM_ID "" CACHE STRING "Apple development team ID used for automatic signing")
set(QENESIS_HLC_DIR "" CACHE PATH "Directory holding the HL/C translation (main.c, hlc.json)")
set(QENESIS_HL_DIR "" CACHE PATH "HashLink source tree (vendor/hashlink)")
set(QENESIS_SDL3_DIR "" CACHE PATH "Install prefix of SDL3 built as a static library for iOS")
set(QENESIS_UV_STUB "" CACHE FILEPATH "C file with the hl.uv natives stubbed (templates/mobile/hlc_uv_stub.c)")
set(QENESIS_RES_DIR "" CACHE PATH "Optional resource directory copied into the bundle as res/; leave empty when the program embeds its resources")
set(QENESIS_ASSET_CATALOG "" CACHE PATH "Optional asset catalog (.xcassets) with an AppIcon icon set; leave empty for no app icon")
set(QENESIS_VERSION "1.0" CACHE STRING "CFBundleShortVersionString")
set(QENESIS_BUILD "1" CACHE STRING "CFBundleVersion")
set(QENESIS_DEVICE_FAMILY "1,2" CACHE STRING "TARGETED_DEVICE_FAMILY: 1 iPhone, 2 iPad, 1,2 both")
set(QENESIS_ORIENTATIONS "UIInterfaceOrientationPortrait;UIInterfaceOrientationPortraitUpsideDown;UIInterfaceOrientationLandscapeLeft;UIInterfaceOrientationLandscapeRight"
	CACHE STRING "Supported UIInterfaceOrientation values")

foreach(required QENESIS_HLC_DIR QENESIS_HL_DIR QENESIS_SDL3_DIR QENESIS_UV_STUB)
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
	${HL}/src/std/sys_ios.m
	${HL_PCRE_SOURCES}
)
target_include_directories(hl PUBLIC ${HL}/src PRIVATE ${HL_INC}/pcre ${HL_INC})
target_compile_definitions(hl PRIVATE HAVE_CONFIG_H PCRE2_STATIC PCRE2_CODE_UNIT_WIDTH=16)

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
set_source_files_properties(${JPEG_SOURCES} PROPERTIES COMPILE_DEFINITIONS "SIZEOF_SIZE_T=8")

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
	${CMAKE_CURRENT_SOURCE_DIR}/hlc_openal_ext_stub.c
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
	${QENESIS_SDL3_DIR}/include
)
target_compile_options(hlnatives PRIVATE -Wno-everything)
target_link_libraries(hlnatives PUBLIC hl)

set(QENESIS_ORIENTATION_ENTRIES "")
foreach(orientation IN LISTS QENESIS_ORIENTATIONS)
	string(APPEND QENESIS_ORIENTATION_ENTRIES "\t\t<string>${orientation}</string>\n")
endforeach()

# The Haxe compiler writes the association settings from the same define used by the app.
file(STRINGS "${QENESIS_HLC_DIR}/layout-share-site.txt" QENOMJ_LAYOUT_SITE)
set(QENOMJ_LAYOUT_HOST "")
set(QENOMJ_LAYOUT_PATH "")
if(QENOMJ_LAYOUT_SITE)
	list(GET QENOMJ_LAYOUT_SITE 0 QENOMJ_LAYOUT_HOST)
	list(GET QENOMJ_LAYOUT_SITE 1 QENOMJ_LAYOUT_PATH)
	configure_file(${CMAKE_CURRENT_SOURCE_DIR}/LayoutShare.entitlements.in
		${CMAKE_CURRENT_BINARY_DIR}/LayoutShare.entitlements @ONLY)
endif()
configure_file(${CMAKE_CURRENT_SOURCE_DIR}/Info.plist.in ${CMAKE_CURRENT_BINARY_DIR}/Info.plist @ONLY)

add_executable(${QENESIS_APP_NAME} MACOSX_BUNDLE ${QENESIS_HLC_DIR}/main.c ${CMAKE_CURRENT_SOURCE_DIR}/hlc_sdl_main.c
	${CMAKE_CURRENT_SOURCE_DIR}/qenesis_ios_files.m ${CMAKE_CURRENT_SOURCE_DIR}/qenomj_ios_links.m)
set_source_files_properties(qenesis_ios_files.m qenomj_ios_links.m PROPERTIES COMPILE_OPTIONS "-fobjc-arc")
set_source_files_properties(${QENESIS_HLC_DIR}/main.c PROPERTIES COMPILE_DEFINITIONS "SDL_main=qenesis_hlc_main")
target_include_directories(${QENESIS_APP_NAME} PRIVATE ${QENESIS_HLC_DIR} ${QENESIS_SDL3_DIR}/include)
target_compile_options(${QENESIS_APP_NAME} PRIVATE -Wno-everything)
target_compile_definitions(${QENESIS_APP_NAME} PRIVATE HLC_SDL_MAIN)
target_link_libraries(${QENESIS_APP_NAME} PRIVATE
	hlnatives hl
	${QENESIS_SDL3_DIR}/lib/libSDL3.a
	z iconv
	"-framework UIKit" "-framework Foundation" "-framework CoreFoundation" "-framework CoreGraphics"
	"-framework QuartzCore" "-framework OpenGLES" "-framework Metal" "-framework CoreAudio"
	"-framework OpenAL" "-framework AudioToolbox" "-framework AVFoundation" "-framework GameController"
	"-framework CoreMotion" "-framework CoreHaptics" "-framework CoreBluetooth"
	"-framework UniformTypeIdentifiers" "-framework CoreVideo" "-framework CoreMedia" "-framework Security"
)
set_target_properties(${QENESIS_APP_NAME} PROPERTIES
	MACOSX_BUNDLE_INFO_PLIST ${CMAKE_CURRENT_BINARY_DIR}/Info.plist
	XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER "${QENESIS_BUNDLE_ID}"
	XCODE_ATTRIBUTE_DEVELOPMENT_TEAM "${QENESIS_TEAM_ID}"
	XCODE_ATTRIBUTE_CODE_SIGN_STYLE "Automatic"
	XCODE_ATTRIBUTE_CODE_SIGN_IDENTITY "Apple Development"
	XCODE_ATTRIBUTE_TARGETED_DEVICE_FAMILY "${QENESIS_DEVICE_FAMILY}"
	XCODE_ATTRIBUTE_IPHONEOS_DEPLOYMENT_TARGET "${CMAKE_OSX_DEPLOYMENT_TARGET}"
)
if(QENOMJ_LAYOUT_HOST)
	set_target_properties(${QENESIS_APP_NAME} PROPERTIES
		XCODE_ATTRIBUTE_CODE_SIGN_ENTITLEMENTS "${CMAKE_CURRENT_BINARY_DIR}/LayoutShare.entitlements")
endif()
# Apple's privacy manifest: no tracking or data collection, and the reasons for the system APIs
# HashLink and SDL call. The App Store refuses an app that uses those APIs without it.
target_sources(${QENESIS_APP_NAME} PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/PrivacyInfo.xcprivacy)
set_source_files_properties(${CMAKE_CURRENT_SOURCE_DIR}/PrivacyInfo.xcprivacy PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
if(QENESIS_ASSET_CATALOG)
	# Xcode compiles the catalog with actool into Assets.car and adds the icon keys
	# (CFBundleIcons) to the app's Info.plist.
	target_sources(${QENESIS_APP_NAME} PRIVATE ${QENESIS_ASSET_CATALOG})
	set_source_files_properties(${QENESIS_ASSET_CATALOG} PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
	set_target_properties(${QENESIS_APP_NAME} PROPERTIES XCODE_ATTRIBUTE_ASSETCATALOG_COMPILER_APPICON_NAME "AppIcon")
endif()
if(QENESIS_RES_DIR)
	add_custom_command(TARGET ${QENESIS_APP_NAME} POST_BUILD
		COMMAND sh -c "rsync -a --delete --exclude .tmp \"$1/\" \"$TARGET_BUILD_DIR/$WRAPPER_NAME/res/\"" rsync-res "${QENESIS_RES_DIR}"
		VERBATIM
	)
endif()
