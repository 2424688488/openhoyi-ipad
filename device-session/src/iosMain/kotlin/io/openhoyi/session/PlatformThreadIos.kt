package io.openhoyi.session

import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.toLong
import platform.posix.pthread_self

@OptIn(ExperimentalForeignApi::class)
actual fun currentOwnerThreadToken(): Any? = pthread_self()?.rawValue?.toLong() ?: 0L
