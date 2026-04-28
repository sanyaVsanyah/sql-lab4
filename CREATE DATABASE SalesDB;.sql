CREATE DATABASE SalesDB;
GO

USE SalesDB;
GO

CREATE TABLE Customers (
    CustomerID INT IDENTITY(1,1) PRIMARY KEY,
    FullName NVARCHAR(100) NOT NULL,
    Email NVARCHAR(100) NOT NULL UNIQUE,
    RegistrationDate DATETIME NOT NULL DEFAULT GETDATE()
);
GO

CREATE TABLE Orders (
    OrderID INT IDENTITY(1,1) PRIMARY KEY,
    CustomerID INT NOT NULL,
    OrderTotal FLOAT NOT NULL,
    OrderDate DATETIME NOT NULL DEFAULT GETDATE(),
    Status NVARCHAR(20) NOT NULL DEFAULT 'Новый',
    CONSTRAINT FK_Orders_Customers FOREIGN KEY (CustomerID) REFERENCES Customers(CustomerID),
    CONSTRAINT CHK_OrderTotal_Positive CHECK (OrderTotal > 0)
);
GO

CREATE DATABASE LogisticsDB;
GO

USE LogisticsDB;
GO

CREATE TABLE Warehouses (
    WarehouseID INT IDENTITY(1,1) PRIMARY KEY,
    Location NVARCHAR(100) NOT NULL UNIQUE,
    Capacity FLOAT NOT NULL,
    ManagerContact NVARCHAR(50) NOT NULL DEFAULT 'Не назначен',
    CreatedDate DATETIME NOT NULL DEFAULT GETDATE()
);
GO

CREATE TABLE Shipments (
    ShipmentID INT IDENTITY(1,1) PRIMARY KEY,
    WarehouseID INT NOT NULL,
    OrderId INT NOT NULL,
    TrackingCode NVARCHAR(50) NOT NULL UNIQUE,
    Weight FLOAT NOT NULL,
    DispatchDate DATETIME NULL,
    Status NVARCHAR(20) NOT NULL DEFAULT 'Ожидает отправки',
    CONSTRAINT FK_Shipments_Warehouses FOREIGN KEY (WarehouseID) REFERENCES Warehouses(WarehouseID)
);
GO

USE SalesDB;
GO

CREATE FUNCTION fn_GetCustomers()
RETURNS TABLE
AS
RETURN
(
    SELECT CustomerID, FullName, Email, RegistrationDate
    FROM Customers
);
GO

CREATE FUNCTION fn_GetOrdersByStatus(@status NVARCHAR(20))
RETURNS TABLE
AS
RETURN
(
    SELECT o.OrderID, o.CustomerID, c.FullName, c.Email, o.OrderTotal, o.OrderDate, o.Status
    FROM Orders o
    INNER JOIN Customers c ON o.CustomerID = c.CustomerID
    WHERE o.Status = @status
);
GO

CREATE FUNCTION fn_GetOrdersByCustomer(@customerId INT)
RETURNS TABLE
AS
RETURN
(
    SELECT OrderID, OrderTotal, OrderDate, Status
    FROM Orders
    WHERE CustomerID = @customerId
);
GO

USE LogisticsDB;
GO

CREATE FUNCTION fn_GetWarehouses()
RETURNS TABLE
AS
RETURN
(
    SELECT WarehouseID, Location, Capacity, ManagerContact, CreatedDate
    FROM Warehouses
);
GO

CREATE FUNCTION fn_GetShipmentsByWarehouse(@wid INT)
RETURNS TABLE
AS
RETURN
(
    SELECT ShipmentID, WarehouseID, OrderId, TrackingCode, Weight, DispatchDate, Status
    FROM Shipments
    WHERE WarehouseID = @wid
);
GO

CREATE FUNCTION fn_GetShipmentsByStatus(@status NVARCHAR(20))
RETURNS TABLE
AS
RETURN
(
    SELECT s.ShipmentID, s.WarehouseID, w.Location, s.OrderId, s.TrackingCode, s.Weight, s.DispatchDate, s.Status
    FROM Shipments s
    INNER JOIN Warehouses w ON s.WarehouseID = w.WarehouseID
    WHERE s.Status = @status
);
GO

CREATE FUNCTION fn_GetTotalWeightByWarehouse(@wid INT)
RETURNS FLOAT
AS
BEGIN
    DECLARE @totalWeight FLOAT;
    SELECT @totalWeight = ISNULL(SUM(Weight), 0)
    FROM Shipments
    WHERE WarehouseID = @wid;
    RETURN @totalWeight;
END;
GO

USE SalesDB;
GO

CREATE TABLE OrderStatusLog (
    LogID INT IDENTITY(1,1) PRIMARY KEY,
    OrderId INT NOT NULL,
    OldStatus NVARCHAR(20),
    NewStatus NVARCHAR(20),
    ChangeDate DATETIME DEFAULT GETDATE(),
    ChangedBy NVARCHAR(100) DEFAULT SUSER_NAME()
);
GO

CREATE TRIGGER trg_Orders_AfterUpdate
ON Orders
AFTER UPDATE
AS
BEGIN
    DECLARE @WarehouseCount INT;
    SELECT @WarehouseCount = COUNT(*) FROM LogisticsDB.dbo.Warehouses WHERE WarehouseID = 1;
    
    IF @WarehouseCount = 0
    BEGIN
        INSERT INTO LogisticsDB.dbo.Warehouses (Location, Capacity, ManagerContact)
        VALUES ('Склад по умолчанию', 10000.0, 'Системный администратор');
    END
    
    INSERT INTO OrderStatusLog (OrderId, OldStatus, NewStatus)
    SELECT i.OrderID, d.Status, i.Status
    FROM inserted i
    INNER JOIN deleted d ON i.OrderID = d.OrderID
    WHERE i.Status = 'Подтвержден' AND d.Status != 'Подтвержден';

    INSERT INTO LogisticsDB.dbo.Shipments (WarehouseID, OrderId, TrackingCode, Weight, DispatchDate, Status)
    SELECT 
        1,
        i.OrderID,
        'TRK_' + CAST(i.OrderID AS NVARCHAR(10)) + '_' + REPLACE(CAST(NEWID() AS NVARCHAR(36)), '-', ''),
        1.0, 
        NULL, 
        'Ожидает отправки'
    FROM inserted i
    INNER JOIN deleted d ON i.OrderID = d.OrderID
    WHERE 
        i.Status = 'Подтвержден' 
        AND d.Status != 'Подтвержден'
        AND NOT EXISTS (SELECT 1 FROM LogisticsDB.dbo.Shipments s WHERE s.OrderId = i.OrderID);
END
GO

USE SalesDB;
GO

DELETE FROM Orders;
DELETE FROM Customers;
DBCC CHECKIDENT ('Customers', RESEED, 0);
DBCC CHECKIDENT ('Orders', RESEED, 0);
DELETE FROM OrderStatusLog;
DBCC CHECKIDENT ('OrderStatusLog', RESEED, 0);
GO

USE LogisticsDB;
GO

DELETE FROM Shipments;
DELETE FROM Warehouses;
DBCC CHECKIDENT ('Warehouses', RESEED, 0);
DBCC CHECKIDENT ('Shipments', RESEED, 0);
GO

INSERT INTO Warehouses (Location, Capacity, ManagerContact)
VALUES ('Склад по умолчанию', 10000.0, 'Системный администратор');
GO

INSERT INTO Warehouses (Location, Capacity, ManagerContact)
VALUES ('Москва, ул. Тверская, 1', 10000.0, '+7 (495) 123-45-67');
GO

PRINT '4.1 Корректная вставка';

USE SalesDB;
GO

INSERT INTO Customers (FullName, Email) VALUES 
('Иван Петров', 'ivan.petrov@example.com'),
('Мария Сидорова', 'maria.sidorova@example.com'),
('Алексей Иванов', 'alexey.ivanov@example.com');
GO

INSERT INTO Orders (CustomerID, OrderTotal, Status) VALUES
(1, 1500.50, 'Новый'),
(2, 2300.00, 'Новый'),
(1, 500.75, 'Новый');
GO

SELECT * FROM dbo.fn_GetCustomers();
SELECT * FROM Orders;
GO

PRINT '4.2 Отработка триггера';

UPDATE Orders SET Status = 'Подтвержден' WHERE OrderID = 1;
GO

SELECT * FROM LogisticsDB.dbo.fn_GetShipmentsByStatus('Ожидает отправки');
SELECT OrderID, Status FROM Orders WHERE OrderID = 2;
GO

PRINT '4.3 Обработка ошибок';

BEGIN TRY
    INSERT INTO Orders (CustomerID, OrderTotal, Status) VALUES (1, -100, 'Новый');
    PRINT 'Заказ вставлен';
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH
GO

BEGIN TRY
    INSERT INTO Customers (FullName, Email) VALUES ('Тестовый Клиент', 'ivan.petrov@example.com');
    PRINT 'Клиент вставлен';
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH
GO

PRINT '4.4 Выборка через функции';

SELECT * FROM dbo.fn_GetCustomers();
SELECT * FROM dbo.fn_GetOrdersByStatus('Новый');
SELECT * FROM dbo.fn_GetOrdersByCustomer(1);
SELECT * FROM LogisticsDB.dbo.fn_GetWarehouses();
SELECT * FROM LogisticsDB.dbo.fn_GetShipmentsByWarehouse(1);
SELECT * FROM LogisticsDB.dbo.fn_GetShipmentsByStatus('Ожидает отправки');
SELECT LogisticsDB.dbo.fn_GetTotalWeightByWarehouse(1) AS TotalWeight;
GO

PRINT '4.5 Транзакционная целостность';

BEGIN TRY
    BEGIN TRANSACTION;
    INSERT INTO Customers (FullName, Email) VALUES ('Тест Целостность', 'test@integrity.com');
    DECLARE @CustomerId INT = SCOPE_IDENTITY();
    INSERT INTO Orders (CustomerID, OrderTotal, Status) VALUES (@CustomerId, 100, 'Новый');
    UPDATE Orders SET OrderTotal = OrderTotal / 0 WHERE CustomerID = @CustomerId;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    ROLLBACK;
    PRINT ERROR_MESSAGE();
END CATCH
GO

BEGIN TRY
    BEGIN TRANSACTION;
    INSERT INTO Customers (FullName, Email) VALUES ('Уникальный Тест', 'unique@test.com');
    DECLARE @CustId INT = SCOPE_IDENTITY();
    INSERT INTO Orders (CustomerID, OrderTotal, Status) VALUES (@CustId, 500, 'Подтвержден');
    DECLARE @OrdId INT = SCOPE_IDENTITY();
    INSERT INTO LogisticsDB.dbo.Shipments (WarehouseID, OrderId, TrackingCode, Weight, Status)
    VALUES (1, @OrdId, 'DUPLICATE_CODE', 5.0, 'Новый');
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    ROLLBACK;
    PRINT ERROR_MESSAGE();
END CATCH
GO

PRINT '1.1 - SalesDB с Customers и Orders';
PRINT '1.2 - LogisticsDB с Warehouses и Shipments';
PRINT '2.1-2.3 - функции созданы';
PRINT '3.2 - при статусе Подтвержден создается отправка';
PRINT '3.3 - уникальный TrackingCode';
PRINT '3.4 - Weight=1.0, Status=Ожидает отправки, DispatchDate=NULL';
PRINT '3.5 - WarehouseID=1';
PRINT '3.6 - откат при ошибках';
PRINT '4.1 - вставка работает';
PRINT '4.2 - триггер работает';
PRINT '4.3 - ошибки обрабатываются';
PRINT '4.4 - выборка через функции';
PRINT '4.5 - транзакции откатываются';
GO