#include <hl.h>
#include <jni.h>
#include <string.h>
#include <sys/stat.h>
#include <SDL3/SDL_system.h>

/**
 * Sharing on Android for HL/C programs (`qenesis.core.ShareSheet`): the program writes a file
 * into the share folder, `<cache>/qenesis-share`, and `share_file` asks the activity
 * (`QenesisActivity.shareFile`) to open the system share sheet for it. `QenesisFileProvider`
 * serves the folder's files to the app the user picks.
 */

#define SHARE_DIR "qenesis-share"

/** The share folder, created when missing; null when it cannot be. */
HL_PRIM vbyte *qenesis_android_share_dir(void) {
	const char *cache = SDL_GetAndroidCachePath();
	if (cache == NULL)
		return NULL;
	int size = (int)(strlen(cache) + 1 + strlen(SHARE_DIR) + 1);
	vbyte *path = hl_gc_alloc_noptr(size);
	strcpy((char *)path, cache);
	strcat((char *)path, "/" SHARE_DIR);
	if (mkdir((char *)path, 0700) != 0) {
		struct stat info;
		if (stat((char *)path, &info) != 0 || !S_ISDIR(info.st_mode))
			return NULL;
	}
	return path;
}

/** Opens the share sheet through the activity class so JNI can find the app method. */
HL_PRIM bool qenesis_android_share_file(vbyte *path, vbyte *mime) {
	JNIEnv *env = (JNIEnv *)SDL_GetAndroidJNIEnv();
	jobject activity = (jobject)SDL_GetAndroidActivity();
	if (env == NULL || activity == NULL)
		return false;
	bool result = false;
	jclass cls = (*env)->GetObjectClass(env, activity);
	jmethodID share = (*env)->GetStaticMethodID(env, cls, "shareFile", "(Ljava/lang/String;Ljava/lang/String;)Z");
	if (share != NULL) {
		jstring jpath = (*env)->NewStringUTF(env, (const char *)path);
		jstring jmime = (*env)->NewStringUTF(env, (const char *)mime);
		result = (*env)->CallStaticBooleanMethod(env, cls, share, jpath, jmime) == JNI_TRUE;
		(*env)->DeleteLocalRef(env, jpath);
		(*env)->DeleteLocalRef(env, jmime);
	}
	if ((*env)->ExceptionCheck(env)) {
		(*env)->ExceptionDescribe(env);
		(*env)->ExceptionClear(env);
		result = false;
	}
	(*env)->DeleteLocalRef(env, cls);
	(*env)->DeleteLocalRef(env, activity);
	return result;
}

static bool clear_jni_error(JNIEnv *env) {
	if (!(*env)->ExceptionCheck(env))
		return false;
	(*env)->ExceptionClear(env);
	return true;
}

/** Queues UTF-8 text sharing on the Android activity. */
HL_PRIM bool qenomj_android_share_text(vbyte *text) {
	JNIEnv *env = (JNIEnv *)SDL_GetAndroidJNIEnv();
	if (env == NULL)
		return false;
	jobject activity = (jobject)SDL_GetAndroidActivity();
	if (activity == NULL)
		return false;
	jclass cls = (*env)->GetObjectClass(env, activity);
	jmethodID share = (*env)->GetStaticMethodID(env, cls, "shareLayoutText", "([B)Z");
	bool result = false;
	if (share != NULL) {
		jsize length = (jsize)strlen((const char *)text);
		jbyteArray bytes = (*env)->NewByteArray(env, length);
		if (bytes != NULL) {
			(*env)->SetByteArrayRegion(env, bytes, 0, length, (const jbyte *)text);
			if (!clear_jni_error(env))
				result = (*env)->CallStaticBooleanMethod(env, cls, share, bytes) == JNI_TRUE;
			(*env)->DeleteLocalRef(env, bytes);
		}
	}
	if (clear_jni_error(env))
		result = false;
	(*env)->DeleteLocalRef(env, cls);
	(*env)->DeleteLocalRef(env, activity);
	return result;
}

/** Returns the next queued layout link as NUL-terminated UTF-8, or null. */
HL_PRIM vbyte *qenomj_android_take_layout_link(void) {
	JNIEnv *env = (JNIEnv *)SDL_GetAndroidJNIEnv();
	if (env == NULL)
		return NULL;
	jobject activity = (jobject)SDL_GetAndroidActivity();
	if (activity == NULL)
		return NULL;
	jclass cls = (*env)->GetObjectClass(env, activity);
	jmethodID take = (*env)->GetStaticMethodID(env, cls, "takeLayoutLink", "()[B");
	vbyte *result = NULL;
	if (take != NULL) {
		jbyteArray bytes = (jbyteArray)(*env)->CallStaticObjectMethod(env, cls, take);
		if (!clear_jni_error(env) && bytes != NULL) {
			jsize length = (*env)->GetArrayLength(env, bytes);
			result = hl_gc_alloc_noptr(length + 1);
			(*env)->GetByteArrayRegion(env, bytes, 0, length, (jbyte *)result);
			result[length] = 0;
			(*env)->DeleteLocalRef(env, bytes);
		}
	}
	if (clear_jni_error(env))
		result = NULL;
	(*env)->DeleteLocalRef(env, cls);
	(*env)->DeleteLocalRef(env, activity);
	return result;
}
