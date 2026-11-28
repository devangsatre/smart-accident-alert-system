package com.accident.alert.exception;

/**
 * Thrown when a requested record does not exist, so the client is told
 * {@code 404 Not Found} instead of the {@code 500} a bare
 * {@link RuntimeException} used to produce.
 *
 * ANALYSIS.md finding F3 records why this matters: the handler already knew how
 * to answer a 404, but no service ever threw a type it recognised, so "you asked
 * for something that is not there" and "the server is broken" arrived
 * identically. A client cannot choose between showing a not-found message and
 * retrying if both look the same.
 */
public class ResourceNotFoundException extends RuntimeException {

    public ResourceNotFoundException(String message) {
        super(message);
    }

    /**
     * Builds the message from the three things a not-found answer is about, so
     * every service words it the same way: the resource, the field it was looked
     * up by, and the value.
     */
    public ResourceNotFoundException(String resource, String field, Object value) {
        super(String.format("%s not found with %s: %s", resource, field, value));
    }
}
