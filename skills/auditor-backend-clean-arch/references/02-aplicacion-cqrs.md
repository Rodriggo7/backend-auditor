# Referencia 02: Capa de Aplicación, CQRS con MediatR y Validaciones

Esta referencia cubre la Unidad 3 (Capa de Aplicación) y Unidad 5 (FluentValidation + ValidationBehavior). Aplica **a ambos servicios**.

---

## 1. CQRS con MediatR (Requisito Obligatorio)

### Qué inspeccionar en `*.Application/`

| Regla | Qué verificar | Severidad si falla |
|-------|---------------|--------------------|
| **MediatR real (no UseCase suelto)** | Los casos de uso deben implementarse como `Commands` (escritura) y `Queries` (lectura) que implementan `IRequest` / `IRequest<TResponse>`, con sus respectivos `IRequestHandler<,>`. Clases `*UseCase` o `*Service` sueltas llamadas directo desde el Controller **no cumplen** este requisito. | `BLOQUEANTE` |
| **Sin handlers vacíos o muertos** | Todo Handler registrado debe tener lógica de orquestación real y ser disparado por algún flujo (endpoint o caso de uso). | `BLOQUEANTE` |
| **Separación Commands vs Queries** | Los Commands mutan estado y pasan por reglas de dominio; las Queries solo leen datos y devuelven DTOs sin efectos secundarios. | `MEJORABLE` |
| **Orquestación vs Regla de negocio** | El Handler orquesta (busca en repositorios, llama métodos de la entidad, invoca servicios externos, persiste y devuelve DTO). NO debe calcular totales a mano en bucles ni mutar propiedades internas saltándose la entidad. | `BLOQUEANTE` |
| **Principio DIP (Inversión de Dependencias)** | Los Handlers inyectan **interfaces** (`I*Repository`, `IPasswordHasher`, `IJwtProvider`, `IPaymentService`), nunca clases concretas de `Infrastructure` ni `DbContext`. | `BLOQUEANTE` |

### Ejemplo genérico de referencia (Command + Handler limpio)
```csharp
public record BorrowBookCommand(Guid MemberId, Guid BookId) : IRequest<Guid>;

public class BorrowBookHandler : IRequestHandler<BorrowBookCommand, Guid>
{
    private readonly IBookRepository _books;
    private readonly ILoanRepository _loans;

    public BorrowBookHandler(IBookRepository books, ILoanRepository loans)
    {
        _books = books;
        _loans = loans;
    }

    public async Task<Guid> Handle(BorrowBookCommand request, CancellationToken ct)
    {
        var book = await _books.GetByIdAsync(request.BookId, ct)
            ?? throw new ResourceNotFoundException(nameof(Book), request.BookId);

        var loan = new Loan(request.MemberId);
        loan.AddBook(book); // Regla delegada al Dominio

        await _books.UpdateAsync(book, ct);
        await _loans.AddAsync(loan, ct);
        return loan.Id;
    }
}
```

---

## 2. DTOs y Contratos de Salida

### Qué inspeccionar

| Regla | Qué verificar | Severidad si falla |
|-------|---------------|--------------------|
| **Nunca exponer entidades de dominio** | Ningún Handler (ni Controller) debe retornar directamente una entidad de `*.Domain.Entities` (ej. `Task<Product>`, `Task<Order>`, `Task<User>`). Debe devolver DTOs, Records o tipos primitivos (`Guid`). | `BLOQUEANTE` |
| **Protección de datos sensibles** | El DTO de usuario (`UserDto` / `UserResponseDto`) **jamás** debe incluir `PasswordHash` ni secretos internos. | `BLOQUEANTE` |
| **Inmutabilidad en DTOs** | Preferir `record` o propiedades `{ get; init; }` para los contratos de entrada/salida. | `NOTA` |

### Buena práctica
Exponer entidades de dominio acopla el contrato público de la API al modelo interno y puede filtrar campos sensibles o provocar ciclos de serialización JSON. Los DTOs definen un contrato explícito y estable.

---

## 3. FluentValidation y Pipeline `ValidationBehavior`

### Qué inspeccionar

| Regla | Qué verificar | Severidad si falla |
|-------|---------------|--------------------|
| **Validators desacoplados** | Los Commands principales cuentan con clases que heredan de `AbstractValidator<TCommand>` (usando `RuleFor` y `RuleForEach` para colecciones como ítems de una orden). | `BLOQUEANTE` |
| **Implementación correcta de `ValidationBehavior`** | Existe `ValidationBehavior<TRequest, TResponse> : IPipelineBehavior<TRequest, TResponse>` que ejecuta todos los `IValidator<TRequest>`, acumula errores, lanza `ValidationException` si hay fallos y **siempre** termina con `return await next();`. | `BLOQUEANTE` |
| **Registro en DI** | Tanto los validadores (`AddValidatorsFromAssembly...`) como el behavior abierto (`cfg.AddOpenBehavior(typeof(ValidationBehavior<,>))`) deben estar registrados en `Program.cs` o `AddApplication()`. Si un validator existe pero no está registrado en DI, nunca se ejecuta. | `BLOQUEANTE` |
| **Sin validación manual en Controllers** | No duplicar validaciones de entrada manuales (`if (string.IsNullOrEmpty(...)) return BadRequest(...)`) dentro de los Controllers si ya existe FluentValidation. | `MEJORABLE` |

### Ejemplo genérico de referencia (`ValidationBehavior`)
```csharp
public class ValidationBehavior<TRequest, TResponse>
    : IPipelineBehavior<TRequest, TResponse>
    where TRequest : notnull
{
    private readonly IEnumerable<IValidator<TRequest>> _validators;

    public ValidationBehavior(IEnumerable<IValidator<TRequest>> validators)
        => _validators = validators;

    public async Task<TResponse> Handle(
        TRequest request,
        RequestHandlerDelegate<TResponse> next,
        CancellationToken cancellationToken)
    {
        if (!_validators.Any())
            return await next();

        var context = new ValidationContext<TRequest>(request);
        var results = await Task.WhenAll(
            _validators.Select(v => v.ValidateAsync(context, cancellationToken)));

        var failures = results
            .SelectMany(r => r.Errors)
            .Where(f => f is not null)
            .ToList();

        if (failures.Count != 0)
            throw new ValidationException(failures);

        return await next();
    }
}
```

> **Nota de versiones de MediatR (evitar falsos positivos):**
> - El ejemplo usa la firma de **MediatR 12.x** (licencia MIT, la habitual en proyectos .NET 8 de la cursada), donde el pipeline continúa con `return await next();`.
> - En versiones recientes (**v13+**, que pasaron a licencia comercial con edición Community gratuita), el delegado `RequestHandlerDelegate<TResponse>` recibe el token, y la forma recomendada es `return await next(cancellationToken);`.
> - Antes de opinar sobre la firma, revisá la `<PackageReference Include="MediatR" Version="...">` del proyecto. **Ninguna de las dos formas es un error** si coincide con la versión instalada. Si el alumno usa MediatR v13+, como mucho dejá una `NOTA` para que confirme que la licencia es aceptable para la cátedra. Nunca lo marques como `BLOQUEANTE` por eso.

---

## 4. Organización y Convenciones

- Estructura esperada por vertical slice / features:
  `Features/{Entidad}/Commands/{Accion}/` (Command, Handler, Validator, Response) y `Features/{Entidad}/Queries/{Consulta}/` (Query, Handler, Dto).
- Nomenclatura clara y consistente: `{Accion}{Entidad}Command`, `Get{Entidad}[By...]Query`, `{Accion}{Entidad}Handler`, `{Command}Validator`.
- Si mezclan convenciones o ponen múltiples casos de uso dentro de un mismo archivo difícil de mantener, marcarlo como `MEJORABLE` o `NOTA`.
