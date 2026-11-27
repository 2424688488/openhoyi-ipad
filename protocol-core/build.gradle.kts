plugins {
    kotlin("multiplatform")
}

kotlin {
    jvmToolchain(17)
    jvm()
    iosArm64()
    iosSimulatorArm64()

    sourceSets {
        commonMain {
            kotlin.srcDir("src/main/kotlin")
        }
        jvmTest {
            kotlin.srcDir("src/test/kotlin")
        }
    }
}

tasks.register<JavaExec>("verify") {
    dependsOn("jvmTestClasses")
    classpath = configurations.getByName("jvmTestRuntimeClasspath") +
        kotlin.jvm().compilations["test"].output.allOutputs
    mainClass.set("io.openhoyi.protocol.ProtocolChecksKt")
}
tasks.named("jvmTest") { dependsOn("verify") }
tasks.check { dependsOn("verify") }
