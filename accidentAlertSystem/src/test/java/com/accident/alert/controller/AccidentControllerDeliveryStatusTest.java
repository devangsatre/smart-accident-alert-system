package com.accident.alert.controller;

import com.accident.alert.dto.AccidentDeliveryStatusResponse;
import com.accident.alert.dto.AlertDeliveryResponse;
import com.accident.alert.security.OwnershipGuard;
import com.accident.alert.service.AccidentService;
import com.accident.alert.service.DeliveryStatusService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;

import static org.mockito.Mockito.when;
import static org.springframework.http.MediaType.APPLICATION_JSON;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * The HTTP contract of {@code GET /api/accident/{id}/deliveries}.
 *
 * Built as a standalone MockMvc rather than a full context: the endpoint is a
 * thin projection over {@link DeliveryStatusService}, and the three status
 * codes it can answer are the whole contract. Pulling in the security filter
 * chain would mean minting a JWT to assert what this test is about, which is
 * the shape of the body, not who may read it.
 *
 * The 200-with-an-empty-list case is asserted explicitly. It is the honest
 * answer for a LOW-severity accident still waiting on the driver, and it must
 * not be conflated with the 404 that means "no such accident".
 *
 * <h2>Why every request sends Accept: application/json</h2>
 *
 * `jackson-dataformat-xml` is on the classpath (it arrives with the Thymeleaf
 * starter), so a request with no Accept header negotiates **XML** and the body
 * becomes an {@code <ApiResponse>} element. The app's {@code ApiClient} always
 * sends {@code Accept: application/json}, so this is a property of the test
 * harness rather than of the endpoint - but it is worth stating, because a
 * test that omitted the header would assert against a representation no real
 * client ever receives.
 */
@ExtendWith(MockitoExtension.class)
@DisplayName("GET /api/accident/{id}/deliveries")
class AccidentControllerDeliveryStatusTest {

    private static final Long ACCIDENT_ID = 5L;

    @Mock
    private AccidentService accidentService;

    @Mock
    private DeliveryStatusService deliveryStatusService;

    /**
     * Ownership itself is covered by the two-driver integration script; here it
     * must simply not obstruct the body shape this class is about. A Mockito
     * mock's void checks do nothing.
     */
    @Mock
    private OwnershipGuard ownershipGuard;

    private MockMvc mockMvc;

    @BeforeEach
    void setUp() {
        AccidentController controller =
                new AccidentController(accidentService, ownershipGuard, deliveryStatusService);
        mockMvc = MockMvcBuilders.standaloneSetup(controller).build();
    }

    private static AlertDeliveryResponse sentSms() {
        return AlertDeliveryResponse.builder()
                .id(1L)
                .channel("SMS")
                .recipient("9876543210")
                .outcome("SENT")
                .attemptedAt(LocalDateTime.now())
                .build();
    }

    /**
     * Named [deliveryStatus] rather than `status` on purpose: `status()` is the
     * statically-imported {@code MockMvcResultMatchers.status()} used in every
     * assertion below, and a same-named helper in this class shadows it.
     */
    private static AccidentDeliveryStatusResponse deliveryStatus(
            List<AlertDeliveryResponse> deliveries, int sent, int failed, int skipped) {
        return AccidentDeliveryStatusResponse.builder()
                .accidentId(ACCIDENT_ID)
                .accidentStatus("ALERT_SENT")
                .alertSent(true)
                .deliveries(deliveries)
                .sentCount(sent)
                .failedCount(failed)
                .skippedCount(skipped)
                .hasAttempts(!deliveries.isEmpty())
                .build();
    }

    @Test
    @DisplayName("answers 200 with the recorded attempts")
    void returnsAttempts() throws Exception {
        when(deliveryStatusService.statusFor(ACCIDENT_ID))
                .thenReturn(Optional.of(deliveryStatus(List.of(sentSms()), 1, 0, 0)));

        mockMvc.perform(get("/api/accident/{id}/deliveries", ACCIDENT_ID)
                        .accept(APPLICATION_JSON))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true))
                .andExpect(jsonPath("$.data.accidentId").value(ACCIDENT_ID))
                .andExpect(jsonPath("$.data.sentCount").value(1))
                .andExpect(jsonPath("$.data.hasAttempts").value(true))
                .andExpect(jsonPath("$.data.deliveries[0].channel").value("SMS"))
                .andExpect(jsonPath("$.data.deliveries[0].outcome").value("SENT"));
    }

    @Test
    @DisplayName("answers 200 with an empty list when nothing has been attempted yet")
    void returnsEmptyList() throws Exception {
        when(deliveryStatusService.statusFor(ACCIDENT_ID))
                .thenReturn(Optional.of(deliveryStatus(List.of(), 0, 0, 0)));

        mockMvc.perform(get("/api/accident/{id}/deliveries", ACCIDENT_ID)
                        .accept(APPLICATION_JSON))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.hasAttempts").value(false))
                .andExpect(jsonPath("$.data.deliveries").isEmpty());
    }

    @Test
    @DisplayName("answers 404 in the standard envelope for an unknown accident")
    void notFound() throws Exception {
        when(deliveryStatusService.statusFor(404L)).thenReturn(Optional.empty());

        mockMvc.perform(get("/api/accident/{id}/deliveries", 404L)
                        .accept(APPLICATION_JSON))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.success").value(false))
                .andExpect(jsonPath("$.message").value("Accident not found: 404"));
    }
}
