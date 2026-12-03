package com.accident.alert.exception;

/**
 * Thrown when a request would create a second copy of something that must be
 * unique for its owner, so the client is told {@code 409 Conflict}.
 *
 * Used for the three uniqueness rules the backend enforces - a driver's email,
 * a driver's phone, a driver's device id - and for a repeated emergency contact
 * number. Before ANALYSIS.md finding F3 was addressed these were bare
 * {@code RuntimeException}s and arrived as 500s, which told a driver signing up
 * that "the server broke" when the truth was "you already have an account".
 */
public class DuplicateResourceException extends RuntimeException {

    public DuplicateResourceException(String message) {
        super(message);
    }
}
