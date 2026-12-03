package com.accident.alert.service;

import com.accident.alert.dto.EmergencyContactRequest;
import com.accident.alert.dto.EmergencyContactResponse;
import com.accident.alert.entity.Driver;
import com.accident.alert.entity.EmergencyContact;
import com.accident.alert.exception.DuplicateResourceException;
import com.accident.alert.exception.ResourceNotFoundException;
import com.accident.alert.repository.DriverRepository;
import com.accident.alert.repository.EmergencyContactRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

/**
 * Emergency contact management.
 *
 * <h2>Two defects fixed here, both recorded in ANALYSIS.md</h2>
 *
 * <p><strong>F3 - ordinary outcomes were 500s.</strong> A missing driver and a
 * repeated phone number used to be bare {@code RuntimeException}s, so both
 * arrived as "Internal server error". The app could not tell "that number is
 * already on your list" from "the server is broken", which are opposite
 * instructions to a driver: fix the form, or try again later. They now throw
 * {@link ResourceNotFoundException} (404) and {@link DuplicateResourceException}
 * (409), whose handlers already existed and were never thrown at.
 *
 * <p><strong>F1 - the endpoints answered 500 after saving.</strong> The
 * controller returned the entity, whose {@code driver} association is
 * {@code FetchType.LAZY}; with {@code spring.jpa.open-in-view=false} the session
 * is closed before Jackson runs, so serialisation failed. As with accidents, the
 * mapping now happens inside the transaction
 * ({@code addContactForApi} and friends) and the API receives a flat DTO.
 */
@Slf4j
@Service
@RequiredArgsConstructor
public class EmergencyContactService {

    private final EmergencyContactRepository contactRepository;
    private final DriverRepository driverRepository;

    /**
     * Add a new emergency contact for a driver.
     */
    @Transactional
    public EmergencyContact addContact(EmergencyContactRequest request) {
        Driver driver = driverRepository.findById(request.getDriverId())
                .orElseThrow(() -> new ResourceNotFoundException(
                        "Driver", "id", request.getDriverId()));

        // Prevent duplicate phone for same driver
        if (contactRepository.existsByDriverIdAndContactPhone(
                request.getDriverId(), request.getContactPhone())) {
            throw new DuplicateResourceException(
                    "Contact with this phone already exists for this driver: "
                            + request.getContactPhone());
        }

        EmergencyContact contact = EmergencyContact.builder()
                .driver(driver)
                .contactName(request.getContactName())
                .contactPhone(request.getContactPhone())
                .contactEmail(request.getContactEmail())
                .relationship(request.getRelationship())
                .priority(request.getPriority() != null ? request.getPriority() : 1)
                .isActive(true)
                .build();

        EmergencyContact saved = contactRepository.save(contact);
        log.info("Emergency contact added. ID: {} for Driver ID: {}", saved.getId(), driver.getId());
        return saved;
    }

    /**
     * Get all active contacts for a driver (ordered by priority).
     */
    @Transactional(readOnly = true)
    public List<EmergencyContact> getContactsByDriver(Long driverId) {
        if (!driverRepository.existsById(driverId)) {
            throw new ResourceNotFoundException("Driver", "id", driverId);
        }
        return contactRepository.findByDriverIdAndIsActiveTrueOrderByPriorityAsc(driverId);
    }

    /**
     * Deactivate (soft-delete) a contact.
     */
    @Transactional
    public EmergencyContact deactivateContact(Long contactId) {
        EmergencyContact contact = contactRepository.findById(contactId)
                .orElseThrow(() -> new ResourceNotFoundException(
                        "EmergencyContact", "id", contactId));
        contact.setIsActive(false);
        return contactRepository.save(contact);
    }

    /**
     * Delete a contact permanently.
     */
    @Transactional
    public void deleteContact(Long contactId) {
        if (!contactRepository.existsById(contactId)) {
            throw new ResourceNotFoundException("EmergencyContact", "id", contactId);
        }
        contactRepository.deleteById(contactId);
        log.info("Emergency contact deleted. ID: {}", contactId);
    }

    /**
     * Update contact priority.
     */
    @Transactional
    public EmergencyContact updatePriority(Long contactId, Integer newPriority) {
        EmergencyContact contact = contactRepository.findById(contactId)
                .orElseThrow(() -> new ResourceNotFoundException(
                        "EmergencyContact", "id", contactId));
        contact.setPriority(newPriority);
        return contactRepository.save(contact);
    }

    // ================================================================
    //  DTO VIEWS (ANALYSIS.md F1)
    // ================================================================

    /**
     * The add endpoint, as the API returns it.
     *
     * <p>Mapped inside the transaction so the lazy {@code driver} proxy can be
     * read while the session is still open. Returning the entity from the
     * controller is what produced ANALYSIS.md F1, where this endpoint answered
     * 500 <em>after</em> the contact had already been saved.
     */
    @Transactional
    public EmergencyContactResponse addContactForApi(EmergencyContactRequest request) {
        return EmergencyContactResponse.from(addContact(request));
    }

    /** One driver's active contacts, ordered by priority, as the API returns them. */
    @Transactional(readOnly = true)
    public List<EmergencyContactResponse> getContactResponsesByDriver(Long driverId) {
        return getContactsByDriver(driverId).stream()
                .map(EmergencyContactResponse::from)
                .toList();
    }

    /** The deactivate endpoint, as the API returns it. */
    @Transactional
    public EmergencyContactResponse deactivateContactForApi(Long contactId) {
        return EmergencyContactResponse.from(deactivateContact(contactId));
    }
}
