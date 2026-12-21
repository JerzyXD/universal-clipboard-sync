package com.clipshare.ui

import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp

@Composable
fun SettingsDialog(
    appState: AppState,
    onDismiss: () -> Unit
) {
    val settings = appState.settings.value
    
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Settings") },
        text = {
            Column {
                // Максимум записей в истории
                Text("Max history entries: ${settings.maxHistoryEntries}")
                Slider(
                    value = settings.maxHistoryEntries.toFloat(),
                    onValueChange = { 
                        val newValue = it.toInt()
                        appState.settings.value = settings.copy(maxHistoryEntries = newValue)
                    },
                    valueRange = 0f..1000f, // 0 = безлимит
                    steps = 99
                )
                Text(
                    if (settings.maxHistoryEntries == 0) " Unlimited" 
                    else " ${settings.maxHistoryEntries} entries",
                    style = MaterialTheme.typography.bodySmall
                )
                
                Spacer(Modifier.height(16.dp))
                
                // Имя устройства
                OutlinedTextField(
                    value = settings.deviceName,
                    onValueChange = { 
                        appState.settings.value = settings.copy(deviceName = it)
                    },
                    label = { Text("Device name") },
                    modifier = Modifier.fillMaxWidth()
                )
                
                Spacer(Modifier.height(16.dp))
                
                // Синхронизация
                Row(
                    horizontalArrangement = Arrangement.SpaceBetween,
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Text("Enable sync")
                    Switch(
                        checked = settings.syncEnabled,
                        onCheckedChange = { 
                            appState.settings.value = settings.copy(syncEnabled = it)
                        }
                    )
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) {
                Text("Done")
            }
        }
    )
}