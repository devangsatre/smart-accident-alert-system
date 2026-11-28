package com.accident.alert.security;

import com.accident.alert.exception.ForbiddenAccessException;
import com.accident.alert.exception.ResourceNotFoundException;
import com.accident.alert.repository.AccidentRepository;
import com.accident.alert.repository.EmergencyContactRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.stereotype.Component;

/**
 * The one place a request asks "is this mine?".
 *
 * <h2>What was wrong</h2>
 *
 * ANALYSIS.md finding F5: every read and write endpoint took the driver id from
 * the URL and handed it straight to a repository. Authentication proved only
 * that the caller was <em>some</em> registered driver, never that the record
 * belonged to them, so any account could read another driver's family contacts,
 * their accident history with GPS coordinates, their live location, and could
 * delete their contacts or file an accident in their name. Registration is open,
 * so "any account" means "anyone with a phone number".
 *
 * <h2>Why a component rather than a filter</h2>
 *
 * Ownership depends on the record, and the record id lives in the path or the
 * body - a filter would have to parse both. The rule is also per endpoint rather
 * than per URL pattern: {@code /api/accident/5} is an accident, {@code
 * /api/accident/all} is not a record at all. Stating the check at the point that
 * knows what is being fetched keeps it visible next to the query it protects.
 *
 * <h2>Why 403 and not 404</h2>
 *
 * "There is no such accident" and "that accident is not yours" are different
 * answers, and collapsing them would make an authorization bug look like
 * ordinary missing data. {@link ForbiddenAccessException} exists for this.
 */
@Slf4j
@Component
@RequiredArgsConstructor
public class OwnershipGuard {

    private final AccidentRepository accidentRepository;
    private final EmergencyContactRepository contactRepository;

    /**
     * The driver making this request, from the verified token.
     *
     * @throws ForbiddenAccessException when the request is not authenticated as
     *         a driver, which means the security chain was misconfigured - a
     *         loud failure is correct here, because silently allowing the
     *         request would reopen exactly the hole this class closes.
     */
    public Long currentDriverId() {
        Authentication authentication = SecurityContextHolder.getContext().getAuthentication();

        if (authentication == null
                || !authentication.isAuthenticated()
                || !(authentication.getDetails() instanceof AuthenticatedDriver driver)
                || driver.id() == null) {
            throw new ForbiddenAccessException(
                    "This request is not associated with a driver account.");
        }

        return driver.id();
    }

    /**
     * The driver a request may act for, taken from the token - never from the
     * request.
     *
     * <p>The difference between this and {@link #requireDriver} is where the
     * trusted value comes from. A body or path that carries {@code driverId} is
     * a hint from the client about what it <em>intends</em>; it is used here
     * only to refuse the request outright when it disagrees with the token.
     * What the controller then passes down to the service is the token's id.
     *
     * <p>That distinction is what keeps the write paths safe under refactoring.
     * {@code requireDriver} rejects a mismatch today, but the endpoint still
     * forwards {@code request.getDriverId()} to the repository afterwards, so
     * the client value stays authoritative one careless edit away from being
     * trusted again. Returning the token's id makes it the only id that exists
     * beyond the controller.
     *
     * @param clientSuppliedDriverId the id the request named, or null when it
     *                               named none
     * @return the authenticated driver's id
     * @throws ForbiddenAccessException when the request named somebody else
     */
    public Long resolveDriver(Long clientSuppliedDriverId) {
        Long actingDriverId = currentDriverId();

        if (clientSuppliedDriverId != null && !actingDriverId.equals(clientSuppliedDriverId)) {
            log.warn("Blocked a request naming driver {} while authenticated as {}.",
                    clientSuppliedDriverId, actingDriverId);
            throw new ForbiddenAccessException(
                    "You can only act on your own driver account.");
        }

        return actingDriverId;
    }

    /**
     * Rejects a request naming a driver other than the caller.
     *
     * @param driverId the id the caller asked for, possibly from the path
     */
    public void requireDriver(Long driverId) {
        Long actingDriverId = currentDriverId();

        if (!actingDriverId.equals(driverId)) {
            log.warn("Blocked cross-driver access: acting driver {} asked for driver {}.",
                    actingDriverId, driverId);
            throw new ForbiddenAccessException(
                    "You can only access your own driver data.");
        }
    }

    /**
     * Rejects a request for an accident that belongs to another driver, and
     * answers 404 when no such accident exists.
     *
     * @return the accident's owner, so the caller need not fetch it again
     */
    public Long requireAccident(Long accidentId) {
        Long ownerId = accidentRepository.findById(accidentId)
                .map(accident -> accident.getDriver() == null
                        ? null
                        : accident.getDriver().getId())
                .orElseThrow(() -> new ResourceNotFoundException(
                        "Accident", "id", accidentId));

        Long actingDriverId = currentDriverId();

        if (ownerId == null || !actingDriverId.equals(ownerId)) {
            log.warn("Blocked cross-driver accident access: acting driver {} asked for accident {} "
                    + "owned by {}.", actingDriverId, accidentId, ownerId);
            throw new ForbiddenAccessException(
                    "You can only access your own accidents.");
        }

        return ownerId;
    }

    /**
     * Rejects a request to read, deactivate or delete a contact belonging to
     * another driver, and answers 404 when no such contact exists.
     *
     * <p>Contacts are the most sensitive record in the system - a name and a
     * phone number for a family member - so this is checked on the delete path
     * as well as the read path.
     */
    public void requireContact(Long contactId) {
        Long ownerId = contactRepository.findById(contactId)
                .map(contact -> contact.getDriver() == null
                        ? null
                        : contact.getDriver().getId())
                .orElseThrow(() -> new ResourceNotFoundException(
                        "EmergencyContact", "id", contactId));

        Long actingDriverId = currentDriverId();

        if (ownerId == null || !actingDriverId.equals(ownerId)) {
            log.warn("Blocked cross-driver contact access: acting driver {} asked for contact {} "
                    + "owned by {}.", actingDriverId, contactId, ownerId);
            throw new ForbiddenAccessException(
                    "You can only access your own emergency contacts.");
        }
    }
}
