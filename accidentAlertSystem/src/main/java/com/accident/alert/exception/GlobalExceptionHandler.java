package com.accident.alert.exception;

import com.accident.alert.dto.ApiResponse;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.security.core.AuthenticationException;
import org.springframework.validation.FieldError;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.MissingServletRequestParameterException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.method.annotation.MethodArgumentTypeMismatchException;

import java.util.LinkedHashMap;
import java.util.Map;
import java.util.stream.Collectors;

/**
 * Turns exceptions into the one envelope every endpoint answers with.
 *
 * <h2>What changed, and why it matters</h2>
 *
 * Before Phase 9 this class declared {@code ResourceNotFoundException},
 * {@code DuplicateResourceException} and {@code AccidentAlertException} as
 * package-private nested classes. They compiled, the handlers were written - and
 * **nothing outside this file could throw them**, because a package-private type
 * cannot be imported by a service in another package. Every service therefore
 * threw bare {@code RuntimeException}, which fell through to
 * {@link #handleGeneral} and became a 500 (ANALYSIS.md finding F3). The three
 * exceptions are now their own public classes, and the services throw them.
 *
 * Two further mappings were missing and are added here:
 *
 * * {@link HttpMessageNotReadableException} - a malformed JSON body used to be
 *   reported as a 500, telling the client its own bug was a server fault
 *   (finding F4).
 * * Path and query binding failures ({@link MethodArgumentTypeMismatchException},
 *   {@link MissingServletRequestParameterException}) - the same class of
 *   client error, previously also a 500.
 *
 * <h2>What a 500 says now</h2>
 *
 * The generic handler used to append {@code ex.getMessage()} to the response.
 * That leaks internal detail - SQL fragments, class names, file paths - onto a
 * surface the app displays to a driver. The message is logged in full and the
 * client is told only that something went wrong, which is the same policy the
 * app already applies to its own unexpected failures.
 */
@Slf4j
@RestControllerAdvice
public class GlobalExceptionHandler {

    /** 404 - the record the client named does not exist. */
    @ExceptionHandler(ResourceNotFoundException.class)
    public ResponseEntity<ApiResponse<Void>> handleNotFound(ResourceNotFoundException ex) {
        return ResponseEntity.status(HttpStatus.NOT_FOUND)
                .body(ApiResponse.error(ex.getMessage()));
    }

    /** 409 - the request would create something that must stay unique. */
    @ExceptionHandler(DuplicateResourceException.class)
    public ResponseEntity<ApiResponse<Void>> handleDuplicate(DuplicateResourceException ex) {
        return ResponseEntity.status(HttpStatus.CONFLICT)
                .body(ApiResponse.error(ex.getMessage()));
    }

    /**
     * 403 - authenticated, but asking for data that is not theirs.
     *
     * ANALYSIS.md F5: every read endpoint took the driver id from the URL, so
     * any account could read any other driver's accident history, family
     * contacts and live location. The controllers now derive the acting driver
     * from the verified JWT and throw this when the two do not match.
     */
    @ExceptionHandler(ForbiddenAccessException.class)
    public ResponseEntity<ApiResponse<Void>> handleForbidden(ForbiddenAccessException ex) {
        return ResponseEntity.status(HttpStatus.FORBIDDEN)
                .body(ApiResponse.error(ex.getMessage()));
    }

    /** 400 - well-formed but not something the service will do. */
    @ExceptionHandler(AccidentAlertException.class)
    public ResponseEntity<ApiResponse<Void>> handleBusinessError(AccidentAlertException ex) {
        return ResponseEntity.status(HttpStatus.BAD_REQUEST)
                .body(ApiResponse.error(ex.getMessage()));
    }

    /**
     * 400 - {@code @Valid} rejected the body.
     *
     * The per-field messages are joined into one sentence rather than dumped as
     * a Java map. The app parses the old {@code Validation failed: {field=...}}
     * shape, so that prefix is kept for compatibility; the wording inside it is
     * now the field messages in a readable order.
     */
    @ExceptionHandler(MethodArgumentNotValidException.class)
    public ResponseEntity<ApiResponse<Void>> handleValidation(
            MethodArgumentNotValidException ex) {

        Map<String, String> errors = new LinkedHashMap<>();
        for (FieldError error : ex.getBindingResult().getFieldErrors()) {
            errors.putIfAbsent(
                    error.getField(),
                    error.getDefaultMessage() == null
                            ? "This value was not accepted."
                            : error.getDefaultMessage());
        }

        String summary = errors.isEmpty()
                ? "Some of the details were not accepted."
                : errors.values().stream().distinct().collect(Collectors.joining(" "));

        return ResponseEntity.status(HttpStatus.BAD_REQUEST)
                .body(ApiResponse.error("Validation failed: " + summary));
    }

    /**
     * 400 - the body was not readable JSON, or not the shape expected.
     *
     * ANALYSIS.md finding F4: this used to fall through to the catch-all and be
     * reported as a 500. A malformed body is a client bug or a version mismatch,
     * never a server fault, and a client that sees 500 may retry a request that
     * will never succeed.
     */
    @ExceptionHandler(HttpMessageNotReadableException.class)
    public ResponseEntity<ApiResponse<Void>> handleUnreadableBody(
            HttpMessageNotReadableException ex) {

        log.warn("Rejected an unreadable request body: {}", ex.getMessage());

        return ResponseEntity.status(HttpStatus.BAD_REQUEST)
                .body(ApiResponse.error(
                        "The request body could not be read. It must be valid JSON, "
                                + "and every value must have the expected type."));
    }

    /** 400 - a path or query parameter could not be converted to the target type. */
    @ExceptionHandler(MethodArgumentTypeMismatchException.class)
    public ResponseEntity<ApiResponse<Void>> handleTypeMismatch(
            MethodArgumentTypeMismatchException ex) {

        return ResponseEntity.status(HttpStatus.BAD_REQUEST)
                .body(ApiResponse.error(
                        "The value '" + ex.getValue() + "' is not valid for '"
                                + ex.getName() + "'."));
    }

    /** 400 - a required query parameter was absent. */
    @ExceptionHandler(MissingServletRequestParameterException.class)
    public ResponseEntity<ApiResponse<Void>> handleMissingParameter(
            MissingServletRequestParameterException ex) {

        return ResponseEntity.status(HttpStatus.BAD_REQUEST)
                .body(ApiResponse.error(
                        "The required parameter '" + ex.getParameterName() + "' is missing."));
    }

    /**
     * 401 - the credentials or the token were rejected.
     *
     * Spring Security's exceptions reach this advice when they are raised inside
     * a controller (bad credentials at login). A rejected bearer token is
     * normally stopped earlier, in the filter chain, and never arrives here.
     */
    @ExceptionHandler(AuthenticationException.class)
    public ResponseEntity<ApiResponse<Void>> handleAuthError(AuthenticationException ex) {
        return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                .body(ApiResponse.error(
                        ex.getMessage() == null || ex.getMessage().isBlank()
                                ? "Invalid email or password"
                                : ex.getMessage()));
    }

    /** 400 - an argument the service rejected without a more specific type. */
    @ExceptionHandler(IllegalArgumentException.class)
    public ResponseEntity<ApiResponse<Void>> handleIllegalArgument(IllegalArgumentException ex) {
        return ResponseEntity.status(HttpStatus.BAD_REQUEST)
                .body(ApiResponse.error(ex.getMessage()));
    }

    /**
     * 500 - the catch-all, and deliberately the last resort.
     *
     * The reason is logged, not returned. A driver does not benefit from a
     * Hibernate message, and echoing it back has historically made genuine bugs
     * look like user error to whoever was reading the app.
     */
    @ExceptionHandler(Exception.class)
    public ResponseEntity<ApiResponse<Void>> handleGeneral(Exception ex) {
        log.error("Unhandled exception while serving a request", ex);

        return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                .body(ApiResponse.error(
                        "The server ran into a problem and could not complete the request."));
    }
}
