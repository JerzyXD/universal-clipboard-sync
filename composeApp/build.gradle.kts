plugins {
    alias(libs.plugins.kotlin.multiplatform)
    alias(libs.plugins.compose.multiplatform)
    alias(libs.plugins.compose.compiler)
}

kotlin {
    jvm("desktop")
    
    sourceSets {
        val desktopMain by getting {
            dependencies {
                implementation(project(":shared"))
                implementation(libs.sqldelight.driver)
                implementation(libs.sqlite.jdbc)
                implementation(compose.desktop.currentOs)
                implementation(compose.material3)
                implementation(compose.materialIconsExtended)
                implementation(libs.coroutines.swing)
            }
        }
    }
}

compose.desktop {
    application {
        mainClass = "com.clipshare.ui.MainKt"
        
        nativeDistributions {
            targetFormats(
                org.jetbrains.compose.desktop.application.dsl.TargetFormat.Dmg,
                org.jetbrains.compose.desktop.application.dsl.TargetFormat.Msi,
                org.jetbrains.compose.desktop.application.dsl.TargetFormat.Exe
            )
            
            packageName = "Universal Clipboard Sync"
            packageVersion = "1.1.0"
            
            linux {
                shortcut = true
            }
            
            windows {
                shortcut = true
                menuGroup = "Universal Clipboard"
                dirChooser = true
            }
            
            macOS {
                bundleID = "com.clipshare.sync"
            }
        }
    }
}