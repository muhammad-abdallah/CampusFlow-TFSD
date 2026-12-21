package com.campusflow.backend.device;

import org.junit.jupiter.api.Test;
import java.util.Base64;
import static org.junit.jupiter.api.Assertions.*;

class DeviceCredentialsTest {
    @Test
    void generatedCredentialsHaveExpectedEncodingAndLength() {
        String key = DeviceCredentials.generate();
        assertTrue(key.matches("[A-Za-z0-9_-]{43}"));
        assertEquals(32, Base64.getUrlDecoder().decode(key).length);
        assertNotEquals(key, DeviceCredentials.generate());
    }

    @Test
    void matchesOnlyCorrectKeyAndKnownHash() {
        assertEquals("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", DeviceCredentials.hash("abc"));
        String key = DeviceCredentials.generate();
        String hash = DeviceCredentials.hash(key);
        assertTrue(DeviceCredentials.matches(key, hash));
        assertFalse(DeviceCredentials.matches(key + "x", hash));
    }
}
