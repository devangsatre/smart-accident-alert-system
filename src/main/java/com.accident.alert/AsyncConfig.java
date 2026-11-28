package com.accident.alert;


import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.scheduling.annotation.EnableAsync;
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
 */
@Configuration
@EnableAsync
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
