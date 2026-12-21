package com.clipshare.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.*
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState

fun main() = application {
    val windowState = rememberWindowState(width = 900.dp, height = 600.dp)

    Window(
        onCloseRequest = ::exitApplication,
        state = windowState,
        title = "Universal Clipboard Sync"
    ) {
        val appContext = remember { AppContext.create() }
        val appState = remember { AppState() }

        LaunchedEffect(appContext) {
            appContext.start(appState)
        }

        DisposableEffect(appContext) {
            onDispose { appContext.stop() }
        }

        MaterialTheme {
            MainScreen(appState, appContext)
        }
    }
}