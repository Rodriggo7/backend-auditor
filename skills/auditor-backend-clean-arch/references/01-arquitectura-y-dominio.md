# Referencia 01: Clean Architecture, Regla de Dependencia y Capa de Dominio

Esta referencia cubre las Unidades 1 y 3 (Capa de Dominio). Aplica **tanto al proyecto principal (E-Commerce) como al segundo servicio**.

---

## 1. Estructura de Capas y Regla de Dependencia

El sistema debe organizarse en 4 proyectos separados dentro de la solución:
- `*.Domain` (Class Library) — Núcleo del negocio.
- `*.Application` (Class Library) — Casos de uso y contratos.
- `*.Infrastructure` (Class Library) — Persistencia y servicios externos.
- `*.Api` / `*.WebApi` / `*.Presentation` (Web API) — Entrada HTTP y Composition Root.

### Qué inspeccionar (`.csproj` y sentencias `using`)

| Regla | Qué verificar | Severidad si falla |
|-------|---------------|--------------------|
| **Domain puro (sin referencias a proyectos)** | `*.Domain.csproj` no debe tener ningún `<ProjectReference>`. | `BLOQUEANTE` |
| **Domain sin frameworks externos** | `*.Domain.csproj` no debe tener `<PackageReference>` a EF Core, ASP.NET Core, MediatR, FluentValidation, BCrypt, Newtonsoft, etc. Solo C# puro. | `BLOQUEANTE` |
| **Application solo depende de Domain** | `*.Application.csproj` solo puede referenciar a `*.Domain.csproj`. Nunca a `Infrastructure` ni a `Api`. | `BLOQUEANTE` |
| **Sin fugas de infraestructura en Application** | Ningún `.cs` en `Application` puede tener `using Microsoft.EntityFrameworkCore;` ni `using Microsoft.AspNetCore.*;`. | `BLOQUEANTE` |
| **Infrastructure apunta hacia adentro** | `*.Infrastructure.csproj` referencia `*.Application` (y `*.Domain`). Nunca a `*.Api`. | `BLOQUEANTE` |
| **Presentation apunta hacia adentro** | `*.Api.csproj` referencia `*.Application` e `*.Infrastructure`. | `BLOQUEANTE` |
| **Limpieza de plantilla** | No deben quedar archivos residuales `Class1.cs` ni carpetas vacías sin propósito (ej. una carpeta `ValueObjects/` vacía sin archivos). | `NOTA` |

### Buena práctica y ejemplo genérico
Las dependencias del código fuente solo apuntan hacia adentro (Dependency Rule). Si `Domain` importa atributos de EF Core o `Application` usa `DbContext`, cualquier cambio de ORM o motor de BD obliga a reescribir reglas de negocio.

```xml
<!-- Ejemplo genérico: MyApp.Domain.csproj limpio -->
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>net8.0</TargetFramework> <!-- o net10.0 según configuración -->
    <Nullable>enable</Nullable>
    <ImplicitUsings>enable</ImplicitUsings>
  </PropertyGroup>
</Project>
```

---

## 2. Entidades y Modelo de Dominio Rico (DDD)

### Qué inspeccionar en `*.Domain/Entities/`

| Regla | Qué verificar | Severidad si falla |
|-------|---------------|--------------------|
| **Encapsulamiento de propiedades** | Las propiedades de las entidades deben usar `private set;` (o `protected set;`), nunca `{ get; set; }` público que permita corromper invariantes desde afuera. | `BLOQUEANTE` |
| **Constructor privado para EF Core** | Si la entidad se persiste con EF Core, debe tener un constructor sin parámetros `private` (o `protected`) para hidratación, evitando que otro código instancie entidades vacías inválidas. | `MEJORABLE` |
| **Creación válida** | El constructor público de negocio (o factory method estático `Create(...)`) debe validar invariantes mínimas y generar el `Guid` de identidad en el dominio (`Id = Guid.NewGuid()`). | `MEJORABLE` |
| **Colecciones protegidas (Aggregate Root)** | Las colecciones hijas (ej. ítems de una entidad padre) deben exponerse como `IReadOnlyCollection<T>` respaldadas por un `private readonly List<T> _items = new();`, modificables solo mediante métodos de negocio del Aggregate Root. | `BLOQUEANTE` |
| **Sin modelo anémico** | Las reglas de negocio de una entidad (ej. descontar stock, calcular totales, transiciones de estado válidas) deben vivir en **métodos de la entidad**, no dispersas en Handlers ni Controllers. | `BLOQUEANTE` |
| **Sin Data Annotations de BD** | No usar atributos `[Table]`, `[Column]`, `[MaxLength]`, `[Key]` de EF/DataAnnotations sobre entidades del Dominio; el mapeo pertenece a Fluent API en Infrastructure. | `MEJORABLE` |

### Ejemplo genérico de referencia (Entidad Rica)
```csharp
namespace Library.Domain.Entities;

public class Loan
{
    public Guid Id { get; private set; }
    public Guid MemberId { get; private set; }
    public string Status { get; private set; } = "Active";
    private readonly List<LoanLine> _lines = new();
    public IReadOnlyCollection<LoanLine> Lines => _lines.AsReadOnly();

    private Loan() { } // Solo para hidratación de EF Core

    public Loan(Guid memberId)
    {
        if (memberId == Guid.Empty)
            throw new DomainRuleException("El socio es obligatorio.");

        Id = Guid.NewGuid();
        MemberId = memberId;
    }

    public void AddBook(Book book)
    {
        book.MarkAsBorrowed(); // La regla vive en el dominio
        _lines.Add(new LoanLine(Id, book.Id));
    }
}
```

---

## 3. Value Objects

### Qué inspeccionar en `*.Domain/ValueObjects/` (cuando aplique)
- Inmutabilidad: implementados como `sealed record` o clase `sealed` sin setters públicos, con igualdad basada en valores (sin `Id`).
- Autovalidación en la construcción (ej. un Value Object `Money` rechaza montos negativos o cero; `Email` valida formato).
- Si el alumno creó la carpeta `ValueObjects/` pero la dejó vacía, sugerir implementarlos donde aporte valor (ej. `Money` en un servicio de pagos) o eliminar la carpeta vacía para mantener prolijidad.

```csharp
// Ejemplo genérico de Value Object inmutable y autovalidado
public sealed record Money
{
    public decimal Amount { get; }
    public string Currency { get; }

    public Money(decimal amount, string currency = "ARS")
    {
        if (amount <= 0)
            throw new DomainRuleException("El monto debe ser mayor a cero.");
        Amount = amount;
        Currency = currency.ToUpperInvariant();
    }
}
```

---

## 4. Excepciones de Dominio (Domain Exceptions)

### Qué inspeccionar en `*.Domain/Exceptions/`

| Regla | Qué verificar | Severidad si falla |
|-------|---------------|--------------------|
| **Jerarquía propia de excepciones** | Existe una clase base `public abstract class DomainException : Exception` y excepciones específicas que heredan de ella (ej. `NotFoundException`, `InsufficientStockException`, `DomainRuleException`, `InvalidPaymentAmountException`). | `BLOQUEANTE` |
| **Uso real en el dominio** | Las entidades lanzan sus excepciones de dominio en lugar de excepciones genéricas (`Exception`) cuando se viola una regla de negocio. | `MEJORABLE` |
| **Sin conocimiento de HTTP** | Las excepciones de dominio NO contienen códigos HTTP (`StatusCodes.Status404NotFound`, etc.). La traducción a HTTP la hace `GlobalExceptionHandler` en la capa API. | `BLOQUEANTE` |

### Ejemplo genérico de referencia
```csharp
public abstract class DomainException : Exception
{
    protected DomainException(string message) : base(message) { }
}

public class ResourceNotFoundException : DomainException
{
    public ResourceNotFoundException(string resource, object id)
        : base($"{resource} con id '{id}' no fue encontrado.") { }
}
```

---

## 5. Puertos / Interfaces y Enums

- **Ubicación de interfaces de repositorio:** La cátedra admite definir los contratos de repositorio tanto en `Domain/Interfaces/` como en `Application/Interfaces/` (o `Application/Contracts/`). **No marcarlo como error** siempre que la implementación viva en `Infrastructure` y se respete el Principio de Inversión de Dependencias (DIP).
- **CancellationToken:** Los métodos asíncronos de las interfaces deberían aceptar `CancellationToken cancellationToken = default` (`MEJORABLE` si falta).
- **Enums de negocio:** Estados como `OrderStatus` o `PaymentStatus` viven en `Domain/Enums/` (o junto a la entidad), nunca duplicados en Infrastructure o Api.
