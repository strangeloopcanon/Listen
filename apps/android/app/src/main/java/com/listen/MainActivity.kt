package com.listen.local

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat

class MainActivity : ComponentActivity() {
    private val sessionLog = mutableStateListOf<String>()
    private var isRecording by mutableStateOf(false)

    private val permissionLauncher = registerForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions()
    ) { grants ->
        if (grants[Manifest.permission.RECORD_AUDIO] == true) {
            startRecorderService()
        } else {
            sessionLog.add(0, "Microphone permission denied")
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()

        setContent {
            MaterialTheme {
                Surface(modifier = Modifier.fillMaxSize()) {
                    ListenApp(
                        isRecording = isRecording,
                        sessionLog = sessionLog,
                        onStart = { requestPermissionsAndStart() },
                        onStop = { stopRecorderService() }
                    )
                }
            }
        }
    }

    private fun requestPermissionsAndStart() {
        val missing = requiredPermissions().filterNot { permission ->
            ContextCompat.checkSelfPermission(this, permission) == PackageManager.PERMISSION_GRANTED
        }

        if (missing.isEmpty()) {
            startRecorderService()
        } else {
            permissionLauncher.launch(missing.toTypedArray())
        }
    }

    private fun startRecorderService() {
        ContextCompat.startForegroundService(
            this,
            Intent(this, RecorderService::class.java).setAction(RecorderService.ACTION_START)
        )
        isRecording = true
        sessionLog.add(0, "Started mic-first recording session")
    }

    private fun stopRecorderService() {
        startService(Intent(this, RecorderService::class.java).setAction(RecorderService.ACTION_STOP))
        isRecording = false
        sessionLog.add(0, "Stopped microphone recording; Android transcription wiring is next.")
    }

    private fun requiredPermissions(): List<String> {
        val permissions = mutableListOf(Manifest.permission.RECORD_AUDIO)
        if (Build.VERSION.SDK_INT >= 33) {
            permissions += Manifest.permission.POST_NOTIFICATIONS
        }
        return permissions
    }
}

@Composable
private fun ListenApp(
    isRecording: Boolean,
    sessionLog: List<String>,
    onStart: () -> Unit,
    onStop: () -> Unit
) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(24.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp)
    ) {
        Text("Listen Android", style = MaterialTheme.typography.headlineMedium)
        Text(
            if (isRecording) {
                "Recording microphone in a foreground service"
            } else {
                "Ready for a manual session"
            },
            style = MaterialTheme.typography.bodyLarge
        )

        Button(
            onClick = if (isRecording) onStop else onStart,
            modifier = Modifier.fillMaxWidth()
        ) {
            Text(if (isRecording) "Stop Recording" else "Start Recording")
        }

        Spacer(modifier = Modifier.height(8.dp))
        Text("Session Log", style = MaterialTheme.typography.titleMedium)

        LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(sessionLog) { item ->
                Text(item, style = MaterialTheme.typography.bodyMedium)
            }
        }
    }
}
