# Referencia 05: Sistema Distribuido, Segundo Servicio y Entregables

Esta referencia cubre la Unidad 8 y el Trabajo Final Integrador (dos servicios independientes comunicados por HTTP).

---

## 1. Segundo Servicio Independiente y Paridad Arquitectónica

El segundo servicio puede corresponder a cualquiera de las 4 opciones válidas de la cátedra:
1. **`PaymentService`:** Request/Response de cobro (ej. aprueba según regla de monto y devuelve `status` + `transactionId`) y actualiza estado de la orden.
2. **`StockService`:** Validación/reserva de inventario distribuida antes de confirmar la orden.
3. **`ShippingService`:** Cotización de envío y generación de código de tracking para enriquecer la orden.
4. **`NotificationService`:** Cola en memoria (`System.Threading.Channels` o `ConcurrentQueue`) + `BackgroundService` (`IHostedService`) respondiendo `202 Accepted`.

### Qué inspeccionar en el Segundo Servicio

| Regla | Qué verificar | Severidad si falla |
|-------|---------------|--------------------|
| **Proyecto y solución independientes** | Tiene su propia solución `.sln` (o conjunto independiente ejecutable) y su propio puerto estático en `Properties/launchSettings.json`, distinto al del E-Commerce, para poder correr ambos en simultáneo. | `BLOQUEANTE` |
| **Misma arquitectura Clean Architecture** | Cuenta con sus 4 capas (`Domain`, `Application`, `Infrastructure`, `Api`) respetando la Regla de Dependencia exactamente igual que el E-Commerce. | `BLOQUEANTE` |
| **CQRS con MediatR real** | Sus endpoints delegan en Commands/Queries con Handlers reales de MediatR (no lógica metida directo en el controller ni clases sueltas). | `BLOQUEANTE` |
| **Dominio encapsulado** | Entidades/Value Objects y excepciones de dominio propias (no clases anémicas vacías). | `BLOQUEANTE` |
| **Persistencia consistente** | Usa EF Core en la misma versión que el E-Commerce (puede usar proveedor `InMemory` si es simple, siempre que esté documentado en el README). | `MEJORABLE` |
| **Validación específica para Opción 4 (`NotificationService`)** | Si eligió `NotificationService`, verificar que realmente exista una cola (`Channel<T>` / `ConcurrentQueue<T>`), un `BackgroundService` registrado con `AddHostedService<...>()`, y que el endpoint responda `202 Accepted` sin bloquear esperando el envío. | `BLOQUEANTE` |

---

## 2. Comunicación HTTP (`E-Commerce -> Segundo Servicio`)

### Qué inspeccionar en el E-Commerce

| Regla | Qué verificar | Severidad si falla |
|-------|---------------|--------------------|
| **Uso de `IHttpClientFactory`** | El cliente HTTP se registra con `AddHttpClient<TInterface, TImplementation>(...)` (Typed Client) o Named Client en DI. **NUNCA** instanciar `new HttpClient()` dentro de un Handler o servicio (causa agotamiento de sockets / DNS stale). | `BLOQUEANTE` |
| **Inversión de Dependencias (DIP)** | La interfaz (ej. `IPaymentService` / `IShippingClient`) y sus DTOs de contrato viven en `ECommerce.Application`. La clase que usa `HttpClient` vive en `ECommerce.Infrastructure`. | `BLOQUEANTE` |
| **`BaseAddress` en `appsettings.json`** | La URL/puerto del segundo servicio se lee desde `IConfiguration` (ej. `Services:Payment` o `ExternalServices:PaymentServiceUrl`). **Nunca** hardcodeada como string literal en código C#. | `BLOQUEANTE` |
| **DTOs dedicados y `System.Text.Json`** | La comunicación viaja con DTOs propios de request/response (`PaymentRequestDto`, `PaymentResponseDto`, etc.). Jamás se serializa una entidad de Dominio por HTTP. | `BLOQUEANTE` |
| **Reacción de negocio a la respuesta** | El Handler del E-Commerce procesa la respuesta del segundo servicio y delega al Dominio el cambio de estado o enriquecimiento de la orden (ej. `order.MarkAsPaid()`, `order.MarkAsPaymentRejected()`, `order.SetTracking(...)`), persistiendo el resultado final. | `BLOQUEANTE` |
| **Manejo de caídas y timeouts** | Debe definirse qué ocurre si el segundo servicio está apagado, devuelve 5xx o excede el timeout: el error se captura limpiamente, la orden queda en un estado coherente (ej. `PaymentFailed` o `Pending`) y el cliente recibe una respuesta clara (idealmente `ProblemDetails`). | `BLOQUEANTE` |
| **Resiliencia con Polly / Timeout (Punto extra)** | Verificar si el Typed Client configura timeout explícito y políticas de reintento (`AddStandardResilienceHandler()` de `Microsoft.Extensions.Http.Resilience` o `Polly`). Si no está, marcar como `MEJORABLE` (punto extra valorado por la cátedra). | `MEJORABLE` |
| **Timeouts sin conflicto (`HttpClient.Timeout` vs pipeline de resiliencia)** | Si usa `AddStandardResilienceHandler()` (o Polly con reintentos), `HttpClient.Timeout` **no puede ser menor** que el timeout total del pipeline (`TotalRequestTimeout`, 30 s por defecto). Si lo es (ej. `client.Timeout = TimeSpan.FromSeconds(10)` sin tocar las opciones del handler), el `HttpClient` corta la request antes de que corran los reintentos y la resiliencia queda anulada en silencio. Lo correcto es configurar los timeouts **dentro** de `AddStandardResilienceHandler(options => ...)` y dejar `client.Timeout = Timeout.InfiniteTimeSpan` (o no tocarlo, si sus 100 s por defecto superan el total del pipeline). | `MEJORABLE` |
| **Decisión de seguridad entre servicios** | La llamada entre servicios puede ir con token/API Key o sin autenticación si es interna; si va sin token, debe estar **justificada explícitamente en el README**. | `MEJORABLE` |

### Ejemplo genérico de referencia (Typed Client + Timeout en `Infrastructure`)

Mostrá **uno solo** de estos dos enfoques según lo que use el alumno. No los mezcles: el timeout lo controla **o** el `HttpClient` **o** el pipeline de resiliencia.

**Enfoque A — Con resiliencia (recomendado, suma punto extra):** los timeouts se configuran dentro del pipeline.
```csharp
// En Infrastructure/DependencyInjection.cs
// Paquete: Microsoft.Extensions.Http.Resilience
var billingBaseUrl = configuration["Services:Billing"]
    ?? throw new InvalidOperationException("Falta configurar Services:Billing en appsettings.");

services.AddHttpClient<IBillingGateway, BillingHttpClient>(client =>
{
    client.BaseAddress = new Uri(billingBaseUrl);
    // El timeout lo controla el pipeline de resiliencia, no el HttpClient.
    // Si acá se pusiera un valor más chico que TotalRequestTimeout, los reintentos nunca correrían.
    client.Timeout = Timeout.InfiniteTimeSpan;
})
.AddStandardResilienceHandler(options =>
{
    options.AttemptTimeout.Timeout = TimeSpan.FromSeconds(5);        // Límite por cada intento
    options.Retry.MaxRetryAttempts = 2;                              // Reintentos ante 5xx / timeouts
    options.TotalRequestTimeout.Timeout = TimeSpan.FromSeconds(20);  // Límite total, reintentos incluidos
    // Regla de validación del handler: CircuitBreaker.SamplingDuration (30 s por defecto)
    // tiene que ser al menos el doble de AttemptTimeout.
});
```

**Enfoque B — Sin resiliencia (mínimo aceptable):** solo un timeout simple en el `HttpClient`, sin agregar `AddStandardResilienceHandler()`.
```csharp
services.AddHttpClient<IBillingGateway, BillingHttpClient>(client =>
{
    client.BaseAddress = new Uri(billingBaseUrl);
    client.Timeout = TimeSpan.FromSeconds(10); // Único timeout: no hay reintentos que se puedan cortar
});
```

```csharp
// En Infrastructure/ExternalServices/BillingHttpClient.cs
public class BillingHttpClient : IBillingGateway
{
    private readonly HttpClient _httpClient;

    public BillingHttpClient(HttpClient httpClient) => _httpClient = httpClient;

    public async Task<BillingResponseDto> ChargeAsync(BillingRequestDto request, CancellationToken ct)
    {
        var response = await _httpClient.PostAsJsonAsync("/api/billing/charge", request, ct);
        response.EnsureSuccessStatusCode();
        return await response.Content.ReadFromJsonAsync<BillingResponseDto>(cancellationToken: ct)
            ?? throw new InvalidOperationException("Respuesta vacía del servicio externo.");
    }
}
```

---

## 3. Entregables y Calidad del `README.md`

### Qué inspeccionar en `README.md` (raíz del repositorio)

| Ítem obligatorio del README | Severidad si falta |
|-----------------------------|--------------------|
| Aclara la organización del repositorio (un repo con dos carpetas o dos repos) | `MEJORABLE` |
| Instrucciones exactas para levantar **ambos servicios** en simultáneo (`dotnet run` / migraciones) | `BLOQUEANTE` |
| Puertos configurados para cada servicio (coincidentes con `launchSettings.json` y `appsettings.json`) | `BLOQUEANTE` |
| Credenciales o procedimiento para usar/crear el **usuario Admin de prueba** | `BLOQUEANTE` |
| Qué opción de segundo servicio se eligió y cuál es su **regla de negocio concreta** | `BLOQUEANTE` |
| Paso a paso para reproducir el flujo completo end-to-end (ej. en Swagger), incluyendo camino feliz y caída del segundo servicio | `MEJORABLE` |
| Justificación breve si la llamada inter-servicios va sin JWT o si el segundo servicio usa EF Core In-Memory | `MEJORABLE` |
