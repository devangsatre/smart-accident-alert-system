package  com.accident.alert.controller;

import com.accident.alert.dto.ApiResponse;
import com.accident.alert.dto.DriverRegisterRequest;
import com.accident.alert.entity.Driver;
import com.accident.alert.service.DriverService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@Slf4j
@RestController
@RequestMapping("/api/driver")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class DriverController {

    private final DriverService driverService;

    /**
     * POST /api/driver/register
     * Register a new driver in the system.
     *
     * Request body:
     * {
     *   "name": "Rahul Sharma",
     *   "email": "rahul@gmail.com",
     *   "phone": "9876543210",
     *   "deviceId": "MOBILE-ABC123",
     *   "vehicleNumber": "MH-12-AB-1234",
     *   "bloodGroup": "B+"
     * }
     */
    @PostMapping("/register")
    public ResponseEntity<ApiResponse<Driver>> registerDriver(
            @Valid @RequestBody DriverRegisterRequest request) {

        log.info("POST /api/driver/register → {}", request.getEmail());
        Driver driver = driverService.registerDriver(request);
        return ResponseEntity
                .status(HttpStatus.CREATED)
                .body(ApiResponse.success("Driver registered successfully", driver));
    }

    /**
     * GET /api/driver/{id}
     * Get driver profile by ID.
     */
    @GetMapping("/{id}")
    public ResponseEntity<ApiResponse<Driver>> getDriverById(@PathVariable Long id) {
        log.info("GET /api/driver/{}", id);
        Driver driver = driverService.getDriverById(id);
        return ResponseEntity.ok(ApiResponse.success("Driver found", driver));
    }

    /**
     * GET /api/driver/device/{deviceId}
     * Get driver by their mobile/IoT device ID.
     * Called by mobile app on startup to verify registration.
     */
    @GetMapping("/device/{deviceId}")
    public ResponseEntity<ApiResponse<Driver>> getDriverByDeviceId(@PathVariable String deviceId) {
        log.info("GET /api/driver/device/{}", deviceId);
        Driver driver = driverService.getDriverByDeviceId(deviceId);
        return ResponseEntity.ok(ApiResponse.success("Driver found", driver));
    }

    /**
     * GET /api/driver/all
     * Get all registered drivers (admin/testing use).
     */
    @GetMapping("/all")
    public ResponseEntity<ApiResponse<List<Driver>>> getAllDrivers() {
        log.info("GET /api/driver/all");
        List<Driver> drivers = driverService.getAllDrivers();
        return ResponseEntity.ok(ApiResponse.success("Found " + drivers.size() + " driver(s)", drivers));
    }

    /**
     * PUT /api/driver/{id}
     * Update driver profile (name, vehicle number, blood group).
     */
    @PutMapping("/{id}")
    public ResponseEntity<ApiResponse<Driver>> updateDriver(
            @PathVariable Long id,
            @RequestBody DriverRegisterRequest request) {

        log.info("PUT /api/driver/{}", id);
        Driver updated = driverService.updateDriver(id, request);
        return ResponseEntity.ok(ApiResponse.success("Driver updated successfully", updated));
    }

    /**
     * DELETE /api/driver/{id}/deactivate
     * Soft-delete: deactivate driver account.
     */
    @DeleteMapping("/{id}/deactivate")
    public ResponseEntity<ApiResponse<Driver>> deactivateDriver(@PathVariable Long id) {
        log.info("DELETE /api/driver/{}/deactivate", id);
        Driver driver = driverService.deactivateDriver(id);
        return ResponseEntity.ok(ApiResponse.success("Driver deactivated", driver));
    }
}
