package com.clipshare.ui

import androidx.compose.runtime.*
import com.clipshare.model.ClipEntry
import com.clipshare.model.PeerInfo
import com.clipshare.settings.AppSettings

/**
 * Глобальное состояние приложения.
 */
class AppState {
    val settings = mutableStateOf(AppSettings())
    val history = mutableStateOf<List<ClipEntry>>(emptyList())
    val peers = mutableStateOf<List<PeerInfo>>(emptyList())
    val searchQuery = mutableStateOf("")
    val isSyncing = mutableStateOf(false)
}