package com.clipshare.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Sync
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.clipshare.model.ClipEntry
import com.clipshare.model.ContentType
import com.clipshare.model.PeerInfo
import java.text.SimpleDateFormat
import java.util.*

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MainScreen(appState: AppState, appContext: AppContext) {
    var showSettings by remember { mutableStateOf(false) }
    var searchText by remember { mutableStateOf("") }
    val scope = rememberCoroutineScope()
    
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Universal Clipboard Sync") },
                actions = {
                    PeersIndicator(appState.peers.value)
                    IconButton(onClick = { showSettings = true }) {
                        Icon(Icons.Default.Settings, contentDescription = "Settings")
                    }
                }
            )
        }
    ) { paddingValues ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(paddingValues)
                .padding(16.dp)
        ) {
            // Поиск (полнотекстовый через FTS5)
            OutlinedTextField(
                value = searchText,
                onValueChange = { 
                    searchText = it
                    appState.searchQuery.value = it
                },
                modifier = Modifier.fillMaxWidth(),
                placeholder = { Text("Search history...") },
                leadingIcon = { Icon(Icons.Default.Search, contentDescription = null) },
                singleLine = true
            )
            
            Spacer(Modifier.height(16.dp))
            
            // Список истории
            val query = appState.searchQuery.value
            val entries = remember(query, appState.history.value) {
                if (query.isBlank()) {
                    appState.history.value
                } else {
                    runCatching { appContext.store.search(query) }.getOrDefault(appState.history.value)
                }
            }

            if (entries.isEmpty()) {
                Box(
                    modifier = Modifier.fillMaxSize(),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = if (query.isBlank())
                            "No clipboard history yet.\nCopy something to get started!"
                        else
                            "Nothing found for \"$query\"",
                        style = MaterialTheme.typography.bodyLarge
                    )
                }
            } else {
                LazyColumn(
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    items(entries) { entry ->
                        ClipEntryCard(entry)
                    }
                }
            }
        }
    }
    
    if (showSettings) {
        SettingsDialog(
            appState = appState,
            onDismiss = { showSettings = false }
        )
    }
}

/** Индикатор обнаруженных пиров в топбаре. */
@Composable
private fun PeersIndicator(peers: List<PeerInfo>) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
        modifier = Modifier.padding(end = 8.dp)
    ) {
        val color = if (peers.isEmpty())
            MaterialTheme.colorScheme.onSurfaceVariant
        else
            MaterialTheme.colorScheme.primary
        Icon(
            Icons.Default.Sync,
            contentDescription = if (peers.isEmpty()) "No peers" else "${peers.size} peer(s) online",
            tint = color
        )
        Text(
            text = if (peers.isEmpty()) "Offline" else peers.joinToString { it.displayName },
            style = MaterialTheme.typography.bodySmall,
            color = color,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
fun ClipEntryCard(entry: ClipEntry) {
    Card(
        modifier = Modifier.fillMaxWidth(),
        onClick = { /* TODO: показать детали */ }
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(12.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = entry.text?.take(100) ?: "[Image]",
                    style = MaterialTheme.typography.bodyMedium,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
                Spacer(Modifier.height(4.dp))
                Text(
                    text = "${entry.sourceDeviceName} · ${formatTimestamp(entry.createdAt)}",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            
            if (entry.pinned) {
                Icon(
                    Icons.Default.Star,
                    contentDescription = "Pinned",
                    tint = MaterialTheme.colorScheme.primary
                )
            }
        }
    }
}

private fun formatTimestamp(millis: Long): String {
    val sdf = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.getDefault())
    return sdf.format(Date(millis))
}