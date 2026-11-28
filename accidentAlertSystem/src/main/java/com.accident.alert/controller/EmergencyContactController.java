package com.accident.alert.controller;

import com.accident.alert.dto.ApiResponse;
import com.accident.alert.dto.EmergencyContactRequest;
import com.accident.alert.dto.EmergencyContactResponse;
import com.accident.alert.security.OwnershipGuard;
import com.accident.alert.service.EmergencyContactService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;

/**
 * Emergency Contact REST Controller
 *
 * BASE URL: /api/contact
 *
 * Endpoints:
 *   POST   /api/contact/add             → Add emergency contact for driver
 *   GET    /api/contact/driver/{id}     → Get all contacts of a driver
 *   DELETE /api/contact/{id}            → Delete a contact
 *   PUT    /api/contact/{id}/deactivate → Deactivate a contact
 *
 * <h2>Every endpoint answers with {@link EmergencyContactResponse}, never the entity</h2>
 *
 * This is ANALYSIS.md F1. {@code EmergencyContact.driver} is a
 * {@code FetchType.LAZY} {@code @ManyToOne} and
 * {@code spring.jpa.open-in-view=false} closes the session before Jackson runs.
 * Returning the entity made Jackson walk into the uninitialised {@code Driver}
 * proxy, so the response became
 * {@code could not initialize proxy [Driver#1] - no Session} → HTTP 500, after
 * the contact had already been written. Mapping inside the service's
 * transaction ({@code ...ForApi}) is what avoids it.
 *
 * <p>The flat DTO is also the shape the Flutter client parses
 * ({@code lib/models/emergency_contact.dart} reads {@code driverId},
 * {@code contactName}, {@code contactPhone}, {@code priority}, {@code isActive}),
 * so the entity response was unusable to the app even when it did serialise.
 */
@Slf4j
@RestController
@RequestMapping("/api/contact")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class EmergencyContactController {

    private final EmergencyContactService contactService;

    /**
     * Decides which driver a request is allowed to act for (ANALYSIS.md F5).
     *
     * <p>Without it any registered account could read another driver's family
     * contacts - names and phone numbers - and delete them.
     */
    private final OwnershipGuard ownershipGuard;

    /**
     * POST /api/contact/add
     *
     * Request body:
     * {
     *   "driverId": 1,
     *   "contactName": "Priya Sharma",
     *   "contactPhone": "9123456789",
     *   "contactEmail": "priya@gmail.com",
     *   "relationship": "wife",
     *   "priority": 1
     * }
     */
    @PostMapping("/add")
    public ResponseEntity<ApiResponse<EmergencyContactResponse>> addContact(
            @Valid @RequestBody EmergencyContactRequest request) {

        // The token decides whose contact this is. A body naming somebody else
        // is refused rather than quietly retargeted, and on success the request
        // is rewritten to carry the authenticated id so nothing downstream can
        // act on the client's value.
        Long driverId = ownershipGuard.resolveDriver(request.getDriverId());
        request.setDriverId(driverId);

        log.info("POST /api/contact/add → Driver ID: {}, Contact: {}",
                driverId, request.getContactPhone());

        EmergencyContactResponse contact = contactService.addContactForApi(request);
        return ResponseEntity
                .status(HttpStatus.CREATED)
                .body(ApiResponse.success("Emergency contact added successfully", contact));
    }

    /**
     * GET /api/contact/driver/{driverId}
     * Get all active contacts for a driver, ordered by priority.
     */
    @GetMapping("/driver/{driverId}")
    public ResponseEntity<ApiResponse<List<EmergencyContactResponse>>> getContactsByDriver(
            @PathVariable Long driverId) {

        log.info("GET /api/contact/driver/{}", driverId);

        ownershipGuard.requireDriver(driverId);

        List<EmergencyContactResponse> contacts =
                contactService.getContactResponsesByDriver(driverId);
        return ResponseEntity.ok(ApiResponse.success(
                "Found " + contacts.size() + " contact(s)", contacts));
    }

    /**
     * PUT /api/contact/{id}/deactivate
     * Soft-delete: deactivate a contact without deleting from DB.
     */
    @PutMapping("/{id}/deactivate")
    public ResponseEntity<ApiResponse<EmergencyContactResponse>> deactivateContact(
            @PathVariable Long id) {
        log.info("PUT /api/contact/{}/deactivate", id);

        ownershipGuard.requireContact(id);

        EmergencyContactResponse contact = contactService.deactivateContactForApi(id);
        return ResponseEntity.ok(ApiResponse.success("Contact deactivated", contact));
    }

    /**
     * DELETE /api/contact/{id}
     * Permanently delete a contact.
     */
    @DeleteMapping("/{id}")
    public ResponseEntity<ApiResponse<Void>> deleteContact(@PathVariable Long id) {
        log.info("DELETE /api/contact/{}", id);

        ownershipGuard.requireContact(id);

        contactService.deleteContact(id);
        return ResponseEntity.ok(ApiResponse.success("Contact deleted successfully"));
    }
}
