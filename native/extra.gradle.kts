
android {
    packaging { jniLibs { useLegacyPackaging = true } }
    buildTypes { getByName("release") { isMinifyEnabled = false; isShrinkResources = false } }
}
dependencies {
    implementation("io.github.junkfood02.youtubedl-android:library:0.18.1")
    implementation("io.github.junkfood02.youtubedl-android:ffmpeg:0.18.1")
}
