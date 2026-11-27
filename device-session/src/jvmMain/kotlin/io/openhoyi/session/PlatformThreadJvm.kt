package io.openhoyi.session

actual fun currentOwnerThreadToken(): Any? = Thread.currentThread()
