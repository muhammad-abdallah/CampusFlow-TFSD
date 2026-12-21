package com.campusflow.backend.docs;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import java.net.URI;
import java.net.http.*;
import java.time.Duration;
import static org.junit.jupiter.api.Assertions.*;
@SpringBootTest(webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties="CAMPUSFLOW_DOCS_ENABLED=false")
class OpenApiDisabledIntegrationTest {
    @Value("${local.server.port}") int port;
    @Test void documentationNotPublicWhenDisabled() throws Exception {
        var http=HttpClient.newHttpClient();
        for(String path:new String[]{"/v3/api-docs","/v3/api-docs.yaml","/swagger-ui/index.html","/swagger-ui.html"}) {
            var r=http.send(HttpRequest.newBuilder(URI.create("http://127.0.0.1:"+port+path))
                    .timeout(Duration.ofSeconds(15)).GET().build(),HttpResponse.BodyHandlers.ofString());
            assertTrue(r.statusCode()==401||r.statusCode()==403||r.statusCode()==404,path+": "+r.statusCode());
        }
    }
}
