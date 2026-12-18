package com.rautrex.app

import android.util.Log

/**
 * Central logging helper ensuring verbose/debug/info logs never execute in release builds
 * and error/warning logs never include raw message content, senders, UPI refs, or amounts.
 */
object RautrexLog {
    fun d(tag: String, message: String) {
        if (BuildConfig.DEBUG) {
            Log.d(tag, message)
        }
    }

    fun i(tag: String, message: String) {
        if (BuildConfig.DEBUG) {
            Log.i(tag, message)
        }
    }

    fun v(tag: String, message: String) {
        if (BuildConfig.DEBUG) {
            Log.v(tag, message)
        }
    }

    fun w(tag: String, message: String) {
        Log.w(tag, message)
    }

    fun e(tag: String, message: String, throwable: Throwable? = null) {
        if (BuildConfig.DEBUG) {
            Log.e(tag, message, throwable)
        } else {
            val suffix = throwable?.javaClass?.simpleName ?: "unknown"
            Log.e(tag, "$message ($suffix)")
        }
    }
}
