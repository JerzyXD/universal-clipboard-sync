package com.clipshare.ui

import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import com.clipshare.clipboard.JvmClipboardMonitor
import com.clipshare.model.ClipEntry
import com.clipshare.settings.AppSettings
import com.clipshare.storage.ClipHistoryStore
import com.clipshare.sync.JvmLocalNetworkSync
import kotlinx.coroutines.*

fun main() = application {
    val windowState = rememberWindowState(width = 900.dp, height = 600.dp)
    
    Window(
        onCloseRequest = ::exitApplication,
        state = windowState,
        title = "Universal Clipboard Sync"
    ) {
        val scope = rememberCoroutineScope()
        val appState = remember { AppState() }
        
        MaterialTheme {
            MainScreen(appState, scope)
        }
    }
}