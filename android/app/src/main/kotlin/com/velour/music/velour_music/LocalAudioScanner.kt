package com.velour.music.velour_music

import android.content.ContentUris
import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.util.Size
import java.io.File
import java.io.FileOutputStream

object LocalAudioScanner {

    fun scan(context: Context, minDurationMs: Long = 5000L): List<Map<String, Any?>> {
        val results = mutableListOf<Map<String, Any?>>()
        val artDir = File(context.cacheDir, "album_art").apply {
            if (!exists()) mkdirs()
        }
        val attemptedAlbumIds = mutableSetOf<Long>()

        val projection = mutableListOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.ALBUM_ID,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.DATA,
            MediaStore.Audio.Media.DATE_ADDED
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            projection.add(MediaStore.Audio.Media.RELATIVE_PATH)
        }

        val selection = "${MediaStore.Audio.Media.IS_MUSIC} != 0 AND ${MediaStore.Audio.Media.DURATION} >= ?"
        val selectionArgs = arrayOf(minDurationMs.toString())
        val sortOrder = "${MediaStore.Audio.Media.TITLE} COLLATE NOCASE ASC"

        context.contentResolver.query(
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
            projection.toTypedArray(),
            selection,
            selectionArgs,
            sortOrder
        )?.use { cursor ->
            val idCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
            val titleCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
            val artistCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
            val albumCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
            val albumIdCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM_ID)
            val durationCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
            val dataCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATA)
            val dateAddedCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATE_ADDED)
            val relPathCol = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                cursor.getColumnIndex(MediaStore.Audio.Media.RELATIVE_PATH)
            } else {
                -1
            }

            while (cursor.moveToNext()) {
                val id = cursor.getLong(idCol)
                val rawTitle = cursor.getString(titleCol)?.trim().orEmpty()
                val rawArtist = cursor.getString(artistCol)?.trim().orEmpty()
                val rawAlbum = cursor.getString(albumCol)?.trim().orEmpty()
                val albumId = cursor.getLong(albumIdCol)
                val durationMs = cursor.getLong(durationCol)
                val filePath = cursor.getString(dataCol).orEmpty()
                val dateAddedSec = cursor.getLong(dateAddedCol)
                val relPath = if (relPathCol >= 0) cursor.getString(relPathCol).orEmpty() else ""

                val contentUri = ContentUris.withAppendedId(
                    MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                    id
                )

                val folderInfo = resolveFolderInfo(filePath, relPath)
                val title = if (rawTitle.isNotEmpty()) {
                    rawTitle
                } else {
                    File(filePath).nameWithoutExtension.ifEmpty { "Unknown Track" }
                }
                val artist = if (rawArtist.isEmpty() || rawArtist == "<unknown>") {
                    "Unknown Artist"
                } else {
                    rawArtist
                }
                val album = if (rawAlbum.isEmpty() || rawAlbum == "<unknown>") {
                    folderInfo.second
                } else {
                    rawAlbum
                }

                val artPath = resolveOrCacheAlbumArt(
                    context = context,
                    artDir = artDir,
                    albumId = albumId,
                    audioUri = contentUri,
                    filePath = filePath,
                    attemptedAlbumIds = attemptedAlbumIds
                )

                results.add(
                    mapOf(
                        "id" to id.toString(),
                        "contentUri" to contentUri.toString(),
                        "filePath" to filePath,
                        "title" to title,
                        "artist" to artist,
                        "album" to album,
                        "albumId" to albumId.toString(),
                        "artworkPath" to artPath,
                        "durationMs" to durationMs,
                        "folderPath" to folderInfo.first,
                        "folderName" to folderInfo.second,
                        "dateAddedMs" to (dateAddedSec * 1000L)
                    )
                )
            }
        }

        return results
    }

    private fun resolveFolderInfo(filePath: String, relPath: String): Pair<String, String> {
        if (filePath.isNotEmpty()) {
            val parent = File(filePath).parentFile
            if (parent != null) {
                val folderPath = parent.absolutePath
                val folderName = parent.name.ifEmpty { "Internal Storage" }
                return folderPath to folderName
            }
        }
        val cleaned = relPath.trimEnd('/')
        if (cleaned.isNotEmpty()) {
            val name = cleaned.substringAfterLast('/', cleaned)
            return cleaned to name
        }
        return "internal_storage" to "Internal Storage"
    }

    private fun resolveOrCacheAlbumArt(
        context: Context,
        artDir: File,
        albumId: Long,
        audioUri: Uri,
        filePath: String,
        attemptedAlbumIds: MutableSet<Long>
    ): String? {
        if (albumId <= 0) return null
        val targetFile = File(artDir, "album_$albumId.jpg")
        if (targetFile.exists() && targetFile.length() > 0) {
            return targetFile.absolutePath
        }
        if (!attemptedAlbumIds.add(albumId)) {
            return null
        }

        // Try Android 10+ loadThumbnail first
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val bitmap = context.contentResolver.loadThumbnail(
                    audioUri,
                    Size(360, 360),
                    null
                )
                FileOutputStream(targetFile).use { out ->
                    bitmap.compress(Bitmap.CompressFormat.JPEG, 85, out)
                }
                bitmap.recycle()
                if (targetFile.exists() && targetFile.length() > 0) {
                    return targetFile.absolutePath
                }
            } catch (_: Exception) {
            }
        }

        // Fallback to embedded ID3 artwork via MediaMetadataRetriever
        val retriever = MediaMetadataRetriever()
        try {
            if (filePath.isNotEmpty() && File(filePath).exists()) {
                retriever.setDataSource(filePath)
            } else {
                retriever.setDataSource(context, audioUri)
            }
            val bytes = retriever.embeddedPicture
            if (bytes != null && bytes.isNotEmpty()) {
                FileOutputStream(targetFile).use { out ->
                    out.write(bytes)
                }
                if (targetFile.exists() && targetFile.length() > 0) {
                    return targetFile.absolutePath
                }
            }
        } catch (_: Exception) {
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
            }
        }

        return null
    }
}
