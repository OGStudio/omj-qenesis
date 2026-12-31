/**
 * The process entry point of an HL/C program on iOS.
 *
 * SDL3's SDL_main.h implements main(), which starts UIKit through SDL_RunApp, makes the app
 * bundle's resource folder the working directory and then calls SDL_main. hlc_main.c names the
 * HL/C entry point SDL_main because the build defines HLC_SDL_MAIN, and the build compiles
 * main.c with SDL_main defined as qenesis_hlc_main, so the entry point is qenesis_hlc_main.
 * SDL_main here makes the app's Documents folder the working directory, since the bundle is
 * read-only, and runs the program.
 */
#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>

int qenesis_hlc_main(int argc, char *argv[]);
void qenesis_ios_enter_documents(void);

/** Switches to the Documents directory and starts the HashLink application. */
int SDL_main(int argc, char *argv[]) {
	qenesis_ios_enter_documents();
	return qenesis_hlc_main(argc, argv);
}
