package com.accident.alert.controller;

import com.accident.alert.dto.ApiResponse;
import com.accident.alert.dto.EmergencyContactRequest;
import com.accident.alert.entity.EmergencyContact;
import com.accident.alert.service.EmergencyContactService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Autowired;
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
 */
@Slf4j
@RestController
@RequestMapping("/api/contact")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class EmergencyContactController {

    private final EmergencyContactService contactService;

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
    public ResponseEntity<ApiResponse<EmergencyContact>> addContact(
            @Valid @RequestBody EmergencyContactRequest request) {

        log.info("POST /api/contact/add → Driver ID: {}, Contact: {}",
                request.getDriverId(), request.getContactPhone());

        EmergencyContact contact = contactService.addContact(request);
        return ResponseEntity
                .status(HttpStatus.CREATED)
                .body(ApiResponse.success("Emergency contact added successfully", contact));
    }

    /**
     * GET /api/contact/driver/{driverId}
     * Get all active contacts for a driver, ordered by priority.
     */
    @GetMapping("/driver/{driverId}")
    public ResponseEntity<ApiResponse<List<EmergencyContact>>> getContactsByDriver(
            @PathVariable Long driverId) {

        log.info("GET /api/contact/driver/{}", driverId);
        List<EmergencyContact> contacts = contactService.getContactsByDriver(driverId);
        return ResponseEntity.ok(ApiResponse.success(
                "Found " + contacts.size() + " contact(s)", contacts));
    }

    /**
     * PUT /api/contact/{id}/deactivate
     * Soft-delete: deactivate a contact without deleting from DB.
     */
    @PutMapping("/{id}/deactivate")
    public ResponseEntity<ApiResponse<EmergencyContact>> deactivateContact(@PathVariable Long id) {
        log.info("PUT /api/contact/{}/deactivate", id);
        EmergencyContact contact = contactService.deactivateContact(id);
        return ResponseEntity.ok(ApiResponse.success("Contact deactivated", contact));
    }

    /**
     * DELETE /api/contact/{id}
     * Permanently delete a contact.
     */
    @DeleteMapping("/{id}")
    public ResponseEntity<ApiResponse<Void>> deleteContact(@PathVariable Long id) {
        log.info("DELETE /api/contact/{}", id);
        contactService.deleteContact(id);
        return ResponseEntity.ok(ApiResponse.success("Contact deleted successfully"));
    }
}
