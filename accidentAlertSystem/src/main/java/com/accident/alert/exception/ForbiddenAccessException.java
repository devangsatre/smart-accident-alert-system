package com.accident.alert.exception;

/**
 * Thrown when a valid request asks for data belonging to another driver, so the
 * client is told {@code 403 Forbidden} rather than being served it.
 *
 * <p>This is ANALYSIS.md finding F5. Every read endpoint used to take the driver
 * id from the URL and hand it to the repository, so any registered account - and
 * registration is public and unverified - could read another driver's accident
 * history with GPS coordinates, their family's names and phone numbers, and
 * their live location.
 *
 * <p>Distinct from {@link ResourceNotFoundException} on purpose. "You asked for
 * something that does not exist" and "you asked for something that is not yours"
 * are different answers, and collapsing them would make an authorization bug
 * look like ordinary missing data.
 */
public class ForbiddenAccessException extends RuntimeException {

    public ForbiddenAccessException(String message) {
        super(message);
    }
}
