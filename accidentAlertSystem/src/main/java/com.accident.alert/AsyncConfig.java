package com.accident.alert;


import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.scheduling.annotation.EnableAsync;
import org.springframework.scheduling.annotation.EnableScheduling;
import org.springframework.scheduling.concurrent.ThreadPoolTaskExecutor;

import java.util.concurrent.Executor;

/**
 * Async Configuration
 *
 * Enables @Async annotation support in the application.
 * Email alerts run in a background thread pool so they don't
 * block the main accident alert flow.
 *
 * Without this:
 *   sendEmergencyAlert() → blocks until every email is sent → slow response
 *
 * With this:
 *   sendEmergencyAlert() → fires emails in background → instant response
 *
 * <h2>Why {@code @EnableScheduling} is here too</h2>
 *
 * It is what turns on {@code @Scheduled}, which {@code ConfirmationTimeoutSweeper}
 * needs to escalate an accident the driver never answered (ANALYSIS.md F2).
 * Without it the sweeper bean would exist and simply never run - the failure
 * would look like working code and a silent absence of alerts, which is the
 * worst possible shape for this bug. Both concerns are "code that runs on its
 * own schedule", so they are declared together where a reader will find them.
 */
@Configuration
@EnableAsync
@EnableScheduling
public class AsyncConfig {

    @Bean(name = "alertExecutor")
    public Executor alertExecutor() {
        ThreadPoolTaskExecutor executor = new ThreadPoolTaskExecutor();
        executor.setCorePoolSize(3);        // 3 background threads always ready
        executor.setMaxPoolSize(10);        // Scale up to 10 if needed
        executor.setQueueCapacity(50);      // Queue up to 50 tasks
        executor.setThreadNamePrefix("AlertThread-");
        executor.initialize();
        return executor;
    }
}
