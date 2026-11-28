package com.accident.alert;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.transaction.annotation.Transactional;

@SpringBootApplication
@Transactional
public class SmartAccidentAlertApplication {

	public static void main(String[] args) {
		SpringApplication.run(SmartAccidentAlertApplication.class, args);
		System.out.println("========================================");
		System.out.println("  Smart Accident Alert System - RUNNING ");
		System.out.println("  Backend API: http://localhost:8081     ");
		System.out.println("========================================");
	}

}
