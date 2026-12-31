package org.qenesis.app;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;
import android.webkit.MimeTypeMap;
import java.io.File;
import java.io.FileNotFoundException;
import java.io.IOException;

/**
 * Serves the files of the share folder ({@code <cache>/qenesis-share}) read-only to the apps a
 * file is shared with, as {@code content://<package>.qenesis.share/<file name>}. A small
 * stand-in for AndroidX's FileProvider, which a Gradle-free build cannot use. The manifest
 * declares it unexported with {@code grantUriPermissions}, so an app can read a file only
 * through the permission the share intent grants it.
 */
public class QenesisFileProvider extends ContentProvider {
	/** Name of the share folder in the app's cache folder. */
	public static final String SHARE_DIR = "qenesis-share";

	private static final String[] DEFAULT_COLUMNS = { OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE };

	/** The authority of this app's provider. */
	public static String authority(Context context) {
		return context.getPackageName() + ".qenesis.share";
	}

	/** The share folder of {@code context}. */
	public static File shareDir(Context context) {
		return new File(context.getCacheDir(), SHARE_DIR);
	}

	/** The content URI of {@code file}, or null when it is not directly in the share folder. */
	public static Uri uriFor(Context context, File file) {
		try {
			File parent = file.getCanonicalFile().getParentFile();
			if (parent == null || !parent.equals(shareDir(context).getCanonicalFile()))
				return null;
		} catch (IOException error) {
			return null;
		}
		return new Uri.Builder().scheme("content").authority(authority(context)).appendPath(file.getName()).build();
	}

	/** Marks the provider ready without additional initialization. */
	@Override
	public boolean onCreate() {
		return true;
	}

	/** The shared file a URI names, or null when it names nothing in the share folder. */
	private File fileFor(Uri uri) {
		String name = uri.getLastPathSegment();
		if (name == null || name.isEmpty() || uri.getPathSegments().size() != 1)
			return null;
		File file = new File(shareDir(getContext()), name);
		return uriFor(getContext(), file) != null && file.isFile() ? file : null;
	}

	/** Opens a shared file in read-only mode. */
	@Override
	public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
		if (!"r".equals(mode))
			throw new FileNotFoundException("Shared files are read-only: " + uri);
		File file = fileFor(uri);
		if (file == null)
			throw new FileNotFoundException("No shared file: " + uri);
		return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY);
	}

	/** Returns the MIME type inferred from the shared filename. */
	@Override
	public String getType(Uri uri) {
		String name = uri.getLastPathSegment();
		int dot = name != null ? name.lastIndexOf('.') : -1;
		String type = dot >= 0 ? MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substring(dot + 1).toLowerCase()) : null;
		return type != null ? type : "application/octet-stream";
	}

	/** Returns requested metadata columns for a shared file. */
	@Override
	public Cursor query(Uri uri, String[] projection, String selection, String[] selectionArgs, String sortOrder) {
		File file = fileFor(uri);
		String[] columns = projection != null ? projection : DEFAULT_COLUMNS;
		MatrixCursor cursor = new MatrixCursor(columns);
		if (file == null)
			return cursor;
		Object[] row = new Object[columns.length];
		for (int i = 0; i < columns.length; i++) {
			if (OpenableColumns.DISPLAY_NAME.equals(columns[i]))
				row[i] = file.getName();
			else if (OpenableColumns.SIZE.equals(columns[i]))
				row[i] = file.length();
		}
		cursor.addRow(row);
		return cursor;
	}

	/** Rejects inserts into the read-only provider. */
	@Override
	public Uri insert(Uri uri, ContentValues values) {
		throw new UnsupportedOperationException("Shared files are read-only");
	}

	/** Rejects updates to shared files. */
	@Override
	public int update(Uri uri, ContentValues values, String selection, String[] selectionArgs) {
		throw new UnsupportedOperationException("Shared files are read-only");
	}

	/** Rejects deletion through the provider. */
	@Override
	public int delete(Uri uri, String selection, String[] selectionArgs) {
		throw new UnsupportedOperationException("Shared files are read-only");
	}
}
