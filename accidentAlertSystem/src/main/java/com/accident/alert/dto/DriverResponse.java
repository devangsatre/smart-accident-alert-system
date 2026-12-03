package com.accident.alert.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

import java.time.LocalDateTime;


/**
 * Clear driver response to the "Are you OK?" prompt.
 *
 * Replaces the ambiguous Boolean driverIsOk, which could not distinguish
 * an explicit "I need help" tap from a silent timeout — the two must be
 * handled differently (NEED_HELP escalates immediately; TIMEOUT only
 * escalates once the allowed attempts are exhausted).
 */
public enum DriverResponse {
    OK,         // Driver tapped "I am OK"
    NEED_HELP,  // Driver tapped "I need help"
    TIMEOUT     // No response before the confirmation timer expired
}


