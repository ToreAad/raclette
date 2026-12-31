package org.raclette;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;

import java.io.File;
import java.io.FileNotFoundException;

/**
 * Lets the program that a file is shared with read it. Nobody can ask for a file here but one whom Android
 * has let do so, for the one address that was shared: the provider is not exported. It has only copies, in a
 * directory of their own, and nothing can be written.
 */
public class SharedFiles extends ContentProvider {
    static File directory(Context context) { return new File(context.getCacheDir(), "shared"); }

    static Uri address(Context context, File file) {
        return new Uri.Builder().scheme("content").authority(context.getPackageName() + ".shared")
            .appendPath(file.getName()).build();
    }

    /** The name alone counts, so that no address leads out of the directory. */
    private File file(Uri uri) throws FileNotFoundException {
        String name = uri.getLastPathSegment();
        File file = new File(directory(getContext()), name == null ? "" : new File(name).getName());
        if (!file.isFile()) throw new FileNotFoundException(uri.toString());
        return file;
    }

    @Override
    public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        if (!mode.equals("r")) throw new FileNotFoundException("It can only be read: " + uri);
        return ParcelFileDescriptor.open(file(uri), ParcelFileDescriptor.MODE_READ_ONLY);
    }

    @Override
    public Cursor query(Uri uri, String[] columns, String selection, String[] arguments, String order) {
        if (columns == null) columns = new String[] { OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE };
        MatrixCursor answer = new MatrixCursor(columns, 1);
        try {
            File file = file(uri);
            MatrixCursor.RowBuilder row = answer.newRow();
            for (String column : columns)
                row.add(column.equals(OpenableColumns.DISPLAY_NAME) ? file.getName()
                        : column.equals(OpenableColumns.SIZE) ? (Object) file.length() : null);
        } catch (FileNotFoundException e) {
            // No row, then.
        }
        return answer;
    }

    @Override
    public boolean onCreate() { return true; }

    /** Android asks the intent for the type, and this only when that has none. */
    @Override
    public String getType(Uri uri) { return "application/octet-stream"; }

    @Override
    public Uri insert(Uri uri, ContentValues values) { throw new UnsupportedOperationException(); }

    @Override
    public int delete(Uri uri, String selection, String[] arguments) { throw new UnsupportedOperationException(); }

    @Override
    public int update(Uri uri, ContentValues values, String selection, String[] arguments) {
        throw new UnsupportedOperationException();
    }
}
