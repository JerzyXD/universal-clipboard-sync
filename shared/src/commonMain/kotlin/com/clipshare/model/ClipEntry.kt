package com.clipshare.model

import kotlinx.serialization.Serializable

/**
 * Единая модель записи буфера обмена.
 * Одинакова для всех платформ (KMP commonMain).
 */
@Serializable
data class ClipEntry(
    val id: Long = 0,
    val contentType: ContentType,
    val text: String? = null,
    val imagePath: String? = null,
    val sourceDeviceId: String,
    val sourceDeviceName: String,
    val createdAt: Long, // epoch millis
    val contentHash: String,
    val pinned: Boolean = false,
    val tags: List<String> = emptyList(),
)

@Serializable
enum class ContentType {
    TEXT,
    IMAGE,
}

/** Информация об обнаруженном пире в локальной сети. */
data class PeerInfo(
    val deviceId: String,
    val displayName: String,
    val host: String,
    val port: Int,
)