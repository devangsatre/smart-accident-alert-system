package com.accident.alert.service;

import com.accident.alert.dto.EmergencyContactRequest;
import com.accident.alert.entity.Driver;
import com.accident.alert.entity.EmergencyContact;
import com.accident.alert.repository.DriverRepository;
import com.accident.alert.repository.EmergencyContactRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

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
                .orElseThrow(() -> new RuntimeException("Driver not found: " + request.getDriverId()));

        // Prevent duplicate phone for same driver
        if (contactRepository.existsByDriverIdAndContactPhone(request.getDriverId(), request.getContactPhone())) {
            throw new RuntimeException("Contact with this phone already exists for driver: " + request.getContactPhone());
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
    public List<EmergencyContact> getContactsByDriver(Long driverId) {
        if (!driverRepository.existsById(driverId)) {
            throw new RuntimeException("Driver not found: " + driverId);
        }
        return contactRepository.findByDriverIdAndIsActiveTrueOrderByPriorityAsc(driverId);
    }

    /**
     * Deactivate (soft-delete) a contact.
     */
    @Transactional
    public EmergencyContact deactivateContact(Long contactId) {
        EmergencyContact contact = contactRepository.findById(contactId)
                .orElseThrow(() -> new RuntimeException("Contact not found: " + contactId));
        contact.setIsActive(false);
        return contactRepository.save(contact);
    }

    /**
     * Delete a contact permanently.
     */
    @Transactional
    public void deleteContact(Long contactId) {
        if (!contactRepository.existsById(contactId)) {
            throw new RuntimeException("Contact not found: " + contactId);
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
                .orElseThrow(() -> new RuntimeException("Contact not found: " + contactId));
        contact.setPriority(newPriority);
        return contactRepository.save(contact);
    }
}
