package io.openhoyi.session

import platform.Foundation.NSThread

actual fun currentOwnerThreadToken(): Any? = NSThread.currentThread
