package com.follow.clash.service.models

import com.follow.clash.common.GlobalState

data class NotificationParams(
    val title: String = GlobalState.APP_NAME,
    val stopText: String = "STOP",
    val onlyStatisticsProxy: Boolean = false,
    val showStopAction: Boolean = true,
)
