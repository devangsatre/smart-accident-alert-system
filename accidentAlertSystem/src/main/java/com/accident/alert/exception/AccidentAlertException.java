package com.accident.alert.exception;

/**
 * Thrown when a request is well-formed but cannot be carried out, so the client
 * is told {@code 400 Bad Request} rather than {@code 500}.
 *
 * The distinction from {@link DuplicateResourceException} and
 * {@link ResourceNotFoundException} is that the request is not wrong about
 * identity or existence - it is wrong about what it is asking for. Re-answering
 * an accident that has already been resolved is the case this was added for: it
 * is a genuine client error, not a server fault, and calling it a 500 invited a
 * retry of an operation that must never be retried.
 */
public class AccidentAlertException extends RuntimeException {

    public AccidentAlertException(String message) {
        super(message);
    }
}
