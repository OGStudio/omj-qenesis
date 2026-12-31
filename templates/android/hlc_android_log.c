#include <android/log.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

/**
 * Sends the program's standard output and error to logcat under QENESIS_LOG_TAG, one line per
 * entry. An Android app's standard streams go nowhere, and HashLink prints `trace` and
 * uncaught errors to them. Runs when `libmain.so` loads, before SDL starts the program.
 */

#ifndef QENESIS_LOG_TAG
#	define QENESIS_LOG_TAG "Qenesis"
#endif

static int log_pipe[2];

static void *log_pump(void *unused) {
	char buffer[1024];
	size_t used = 0;
	ssize_t count;
	while( (count = read(log_pipe[0], buffer + used, sizeof(buffer) - 1 - used)) > 0 ) {
		used += (size_t)count;
		buffer[used] = 0;
		char *start = buffer;
		char *end;
		while( (end = strchr(start, '\n')) != NULL ) {
			*end = 0;
			__android_log_write(ANDROID_LOG_INFO, QENESIS_LOG_TAG, start);
			start = end + 1;
		}
		used = (size_t)(buffer + used - start);
		if( used == sizeof(buffer) - 1 ) {
			__android_log_write(ANDROID_LOG_INFO, QENESIS_LOG_TAG, start);
			used = 0;
		} else if( start != buffer )
			memmove(buffer, start, used);
	}
	return NULL;
}

__attribute__((constructor)) static void log_redirect(void) {
	pthread_t thread;
	setvbuf(stdout, NULL, _IOLBF, 0);
	setvbuf(stderr, NULL, _IONBF, 0);
	if( pipe(log_pipe) != 0 )
		return;
	dup2(log_pipe[1], STDOUT_FILENO);
	dup2(log_pipe[1], STDERR_FILENO);
	if( pthread_create(&thread, NULL, log_pump, NULL) == 0 )
		pthread_detach(thread);
}
