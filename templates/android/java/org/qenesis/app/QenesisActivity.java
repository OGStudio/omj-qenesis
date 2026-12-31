package org.qenesis.app;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.content.pm.ActivityInfo;
import android.content.pm.PackageManager;
import android.os.Bundle;
import android.system.ErrnoException;
import android.system.Os;
import android.util.Log;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.util.ArrayDeque;
import org.libsdl.app.SDLActivity;

/**
 * The activity of a Qenesis app: SDL's activity running the HL/C program in {@code libmain.so},
 * which also holds SDL.
 *
 * <p>The launching intent can set environment variables and program arguments, which a desktop
 * build gets from its command line: every string extra named {@code env.NAME} sets {@code NAME},
 * and the string array extra {@code args} becomes the arguments after the program name.
 * {@code qbt run <entry> android} passes the debug server port this way.
 *
 * <p>When the manifest's {@code org.qenesis.fullscreen} meta-data of this activity is true, the
 * app always runs in SDL's immersive full-screen mode: the status and navigation bars are hidden,
 * a swipe from the edge shows them for a moment, and the app draws into the display cutout. SDL
 * enters that mode only for a full-screen SDL window, so every window style change is turned
 * into a full-screen one.
 *
 * <p>{@link #shareFile} opens the system share sheet for a file of the share folder
 * ({@code qenesis.core.ShareSheet}, through {@code templates/android/qenesis_android_share.c}).
 */
public class QenesisActivity extends SDLActivity {
	/** Prefix of the intent extras that set environment variables. */
	public static final String ENV_EXTRA_PREFIX = "env.";

	/** Intent extra holding the program arguments as a string array. */
	public static final String ARGS_EXTRA = "args";

	/** Activity meta-data that keeps the app in immersive full-screen mode. */
	public static final String FULLSCREEN_META_DATA = "org.qenesis.fullscreen";
	private static final int MAX_LAYOUT_LINK_LENGTH = 112 * 1024;
	private static final int MAX_PENDING_LAYOUT_LINKS = 8;
	private static final ArrayDeque<String> layoutLinks = new ArrayDeque<>();

	/** Queues the launch link and hides it from SDL's filename handling. */
	@Override
	protected void onCreate(Bundle savedInstanceState) {
		Intent intent = getIntent();
		if (intent != null && Intent.ACTION_VIEW.equals(intent.getAction())) {
			if (savedInstanceState == null)
				receiveLayoutLink(intent);
			setIntent(new Intent(Intent.ACTION_VIEW));
		} else {
			applyEnvironment(intent);
		}
		super.onCreate(savedInstanceState);
	}

	/** Queues a link received after the activity has started. */
	@Override
	protected void onNewIntent(Intent intent) {
		super.onNewIntent(intent);
		if (Intent.ACTION_VIEW.equals(intent.getAction()))
			receiveLayoutLink(intent);
	}

	/** Supplies a default export filename when SDL omits it. */
	@Override
	public void startActivityForResult(Intent intent, int requestCode) {
		if (Intent.ACTION_CREATE_DOCUMENT.equals(intent.getAction())) {
			CharSequence title = intent.getCharSequenceExtra(Intent.EXTRA_TITLE);
			if (title == null || title.toString().trim().isEmpty())
				intent.putExtra(Intent.EXTRA_TITLE, "layout.qmjl");
		}
		super.startActivityForResult(intent, requestCode);
	}

	private void receiveLayoutLink(Intent intent) {
		Uri uri = intent.getData();
		if (uri == null || (!"https".equals(uri.getScheme()) && !"http".equals(uri.getScheme())))
			return;
		String fragment = uri.getEncodedFragment();
		if (fragment == null || (!fragment.startsWith("l=") && !fragment.startsWith("c="))
				|| uri.toString().length() > MAX_LAYOUT_LINK_LENGTH || uri.getEncodedQuery() != null)
			return;
		Bundle config = getActivityMetadata();
		String host = config == null ? null : config.getString("org.qenomj.layoutShareHost");
		String path = uri.getEncodedPath();
		if (path == null || path.isEmpty())
			path = "/";
		if (host == null || !host.equalsIgnoreCase(uri.getEncodedAuthority())
				|| !path.equals(config.getString("org.qenomj.layoutSharePath")))
			return;
		String link = uri.buildUpon().scheme("https").build().toString();
		synchronized (layoutLinks) {
			if (layoutLinks.size() == MAX_PENDING_LAYOUT_LINKS)
				layoutLinks.removeFirst();
			layoutLinks.addLast(link);
		}
	}

	/** Removes one link for the HL/C thread. Called after the UI can show its preview. */
	public static byte[] takeLayoutLink() {
		synchronized (layoutLinks) {
			String link = layoutLinks.pollFirst();
			return link == null ? null : link.getBytes(StandardCharsets.UTF_8);
		}
	}

	/** Keeps window-style commands fullscreen when required by the activity. */
	@Override
	protected boolean sendCommand(int command, Object data) {
		if (command == COMMAND_CHANGE_WINDOW_STYLE && isFullscreen())
			data = Integer.valueOf(1);
		return super.sendCommand(command, data);
	}

	/** Returns the native application library to load. */
	@Override
	protected String[] getLibraries() {
		return new String[] { "main" };
	}

	/** Returns program arguments from the launch intent. */
	@Override
	protected String[] getArguments() {
		Intent intent = getIntent();
		String[] args = intent != null ? intent.getStringArrayExtra(ARGS_EXTRA) : null;
		return args != null ? args : new String[0];
	}

	/**
	 * Opens the system share sheet ({@code Intent.ACTION_SEND} in a chooser) for the file at
	 * {@code path}, which must lie directly in the share folder that {@link QenesisFileProvider}
	 * serves. Called from the program's thread through JNI; the sheet opens on the UI thread.
	 *
	 * @return false when there is no activity or the file is outside the share folder.
	 */
	public static boolean shareFile(String path, final String mimeType) {
		Context context = SDLActivity.getContext();
		if (!(context instanceof Activity))
			return false;
		final Activity activity = (Activity) context;
		final Uri uri = QenesisFileProvider.uriFor(activity, new File(path));
		if (uri == null)
			return false;
		activity.runOnUiThread(new Runnable() {
			/** Opens the file chooser with a read grant carried by the clip data. */
			@Override
			public void run() {
				Intent send = new Intent(Intent.ACTION_SEND);
				send.setType(mimeType);
				send.putExtra(Intent.EXTRA_STREAM, uri);
				send.setClipData(ClipData.newRawUri(null, uri));
				send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
				try {
					activity.startActivity(Intent.createChooser(send, null));
				} catch (ActivityNotFoundException error) {
					Log.w("Qenesis", "No app can receive the shared file: " + error.getMessage());
				}
			}
		});
		return true;
	}

	/** Schedules text sharing on the UI thread, with a clipboard fallback if the chooser fails to open. */
	public static boolean shareLayoutText(byte[] text) {
		Context context = SDLActivity.getContext();
		if (!(context instanceof Activity))
			return false;
		Activity activity = (Activity) context;
		if (activity.isFinishing() || activity.isDestroyed())
			return false;
		activity.runOnUiThread(new Runnable() {
			/** Shares the UTF-8 text or copies it when the chooser fails. */
			@Override
			public void run() {
				String sharedText = new String(text, StandardCharsets.UTF_8);
				Intent send = new Intent(Intent.ACTION_SEND);
				send.setType("text/plain");
				send.putExtra(Intent.EXTRA_TEXT, sharedText);
				try {
					activity.startActivity(Intent.createChooser(send, null));
				} catch (ActivityNotFoundException | SecurityException error) {
					Log.w("Qenesis", "Cannot open the text share sheet: " + error.getMessage());
					try {
						ClipboardManager clipboard = (ClipboardManager) activity.getSystemService(Context.CLIPBOARD_SERVICE);
						if (clipboard != null)
							clipboard.setPrimaryClip(ClipData.newPlainText("Qenesis", sharedText));
						else
							Log.w("Qenesis", "The clipboard service is unavailable for shared text");
					} catch (SecurityException clipboardError) {
						Log.w("Qenesis", "Cannot copy shared text: " + clipboardError.getMessage());
					}
				}
			}
		});
		return true;
	}

	private boolean isFullscreen() {
		Bundle config = getActivityMetadata();
		return config != null && config.getBoolean(FULLSCREEN_META_DATA, false);
	}

	private Bundle getActivityMetadata() {
		try {
			ActivityInfo info = getPackageManager().getActivityInfo(getComponentName(), PackageManager.GET_META_DATA);
			return info.metaData;
		} catch (PackageManager.NameNotFoundException error) {
			return null;
		}
	}

	private static void applyEnvironment(Intent intent) {
		Bundle extras = intent != null ? intent.getExtras() : null;
		if (extras == null)
			return;
		for (String key : extras.keySet()) {
			if (!key.startsWith(ENV_EXTRA_PREFIX))
				continue;
			Object value = extras.get(key);
			if (!(value instanceof String))
				continue;
			try {
				Os.setenv(key.substring(ENV_EXTRA_PREFIX.length()), (String) value, true);
			} catch (ErrnoException error) {
				Log.w("Qenesis", "Cannot set " + key + ": " + error.getMessage());
			}
		}
	}
}
