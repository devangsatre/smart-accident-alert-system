package com.accident.alert.service;

import com.accident.alert.dto.AccidentDeliveryStatusResponse;
import com.accident.alert.entity.Accident;
import com.accident.alert.entity.AlertChannel;
import com.accident.alert.entity.AlertDelivery;
import com.accident.alert.entity.AlertDeliveryOutcome;
import com.accident.alert.repository.AccidentRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * The status read the app's delivery panel depends on.
 *
 * The three cases that must be distinguishable - unknown accident, an accident
 * with nothing attempted yet, and an accident with recorded attempts - are
 * asserted individually, because collapsing any two of them would make the
 * screen lie about an emergency.
 */
@ExtendWith(MockitoExtension.class)
@DisplayName("DeliveryStatusService")
class DeliveryStatusServiceTest {

    private static final Long ACCIDENT_ID = 11L;

    @Mock
    private AccidentRepository accidentRepository;

    @Mock
    private AlertDeliveryTracker deliveryTracker;

    private DeliveryStatusService service;

    @BeforeEach
    void setUp() {
        service = new DeliveryStatusService(accidentRepository, deliveryTracker);
    }

    private static Accident accident() {
        return Accident.builder()
                .id(ACCIDENT_ID)
                .status(Accident.AccidentStatus.ALERT_SENT)
                .alertSent(true)
                .build();
    }

    private static AlertDelivery delivery(
            AlertChannel channel, AlertDeliveryOutcome outcome, String recipient) {
        return AlertDelivery.builder()
                .accidentId(ACCIDENT_ID)
                .channel(channel)
                .recipient(recipient)
                .outcome(outcome)
                .build();
    }

    @Test
    @DisplayName("returns empty for an unknown accident, so the controller can answer 404")
    void unknownAccident() {
        when(accidentRepository.findById(999L)).thenReturn(Optional.empty());

        assertThat(service.statusFor(999L)).isEmpty();
        verify(deliveryTracker, never()).deliveriesFor(999L);
    }

    @Test
    @DisplayName("returns empty for a null id without touching the repository")
    void nullId() {
        assertThat(service.statusFor(null)).isEmpty();
        verify(accidentRepository, never()).findById(org.mockito.ArgumentMatchers.anyLong());
    }

    @Test
    @DisplayName("an accident with nothing attempted yet is present, with an empty list")
    void noAttemptsYet() {
        when(accidentRepository.findById(ACCIDENT_ID)).thenReturn(Optional.of(accident()));
        when(deliveryTracker.deliveriesFor(ACCIDENT_ID)).thenReturn(List.of());

        Optional<AccidentDeliveryStatusResponse> status = service.statusFor(ACCIDENT_ID);

        assertThat(status).isPresent();
        assertThat(status.get().getDeliveries()).isEmpty();
        assertThat(status.get().isHasAttempts()).isFalse();
        assertThat(status.get().getAccidentStatus()).isEqualTo("ALERT_SENT");
    }

    @Test
    @DisplayName("reports the accident's own status alongside the recorded attempts")
    void withAttempts() {
        when(accidentRepository.findById(ACCIDENT_ID)).thenReturn(Optional.of(accident()));
        when(deliveryTracker.deliveriesFor(ACCIDENT_ID)).thenReturn(List.of(
                delivery(AlertChannel.SMS, AlertDeliveryOutcome.SENT, "9876543210"),
                delivery(AlertChannel.EMAIL, AlertDeliveryOutcome.FAILED, "a@b.com"),
                delivery(AlertChannel.WHATSAPP, AlertDeliveryOutcome.SKIPPED, "9876543210"),
                delivery(AlertChannel.AMBULANCE_CALL, AlertDeliveryOutcome.SENT, "+919529470627")));

        AccidentDeliveryStatusResponse status = service.statusFor(ACCIDENT_ID).orElseThrow();

        assertThat(status.getAccidentId()).isEqualTo(ACCIDENT_ID);
        assertThat(status.isHasAttempts()).isTrue();
        assertThat(status.getDeliveries()).hasSize(4);
        assertThat(status.getSentCount()).isEqualTo(2);
        assertThat(status.getFailedCount()).isEqualTo(1);
        assertThat(status.getSkippedCount()).isEqualTo(1);
    }

    @Test
    @DisplayName("keeps the accident visible when the delivery bookkeeping cannot be read")
    void survivesTrackerFailure() {
        // AlertDeliveryTracker degrades to an empty list; the status read must
        // still report the accident rather than failing the whole screen.
        when(accidentRepository.findById(ACCIDENT_ID)).thenReturn(Optional.of(accident()));
        when(deliveryTracker.deliveriesFor(ACCIDENT_ID)).thenReturn(List.of());

        assertThat(service.statusFor(ACCIDENT_ID)).isPresent();
    }
}
