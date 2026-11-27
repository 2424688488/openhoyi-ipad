package io.openhoyi.session

/** Opaque token representing the current thread for owner-thread assertions. */
expect fun currentOwnerThreadToken(): Any?
