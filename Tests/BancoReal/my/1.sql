SET NAMES utf8mb4;
USE vendas;
CREATE TABLE clientes (id int AUTO_INCREMENT PRIMARY KEY, nome varchar(80) NOT NULL, email varchar(80), senha varchar(80), saldo decimal(10,2) DEFAULT 0, ativo bit(1) DEFAULT b'1', criado datetime DEFAULT CURRENT_TIMESTAMP, foto blob) ENGINE=InnoDB;
INSERT INTO clientes (nome, email, senha, saldo, foto) WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 120) SELECT CONCAT('Cliente ', i), CONCAT('c', i, '@exemplo.com'), CONCAT('segredo-', i), i * 1.5, x'0102' FROM n;
CREATE TABLE pedidos (id int AUTO_INCREMENT PRIMARY KEY, cliente_id int NOT NULL, estado enum('aberto','pago') DEFAULT 'aberto', total decimal(10,2), dobro decimal(12,2) GENERATED ALWAYS AS (total * 2) STORED, dados json, FOREIGN KEY (cliente_id) REFERENCES clientes(id) ON DELETE CASCADE) ENGINE=InnoDB;
INSERT INTO pedidos (cliente_id, total, dados) WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 200) SELECT 1 + i % 60, i, JSON_OBJECT('nota', i, 'token', CONCAT('tok-', i)) FROM n;
CREATE TABLE soltos (id int PRIMARY KEY, nome text) ENGINE=InnoDB; INSERT INTO soltos VALUES (1, 'um'), (2, 'dois\nlinhas\t"aspas" ''x'' \\ fim'), (3, NULL), (4, ''), (5, 'NULL');
CREATE TABLE `Notas Novas` (`Nº` int PRIMARY KEY, `de quem` text, `select` text) ENGINE=InnoDB; INSERT INTO `Notas Novas` VALUES (1, 'Ana', 'x');
CREATE TABLE itens (a int, b varchar(20), qtd int, PRIMARY KEY (a, b)) ENGINE=InnoDB; INSERT INTO itens VALUES (1, 'x', 5), (1, 'y', 6);
CREATE TABLE semchave (t text) ENGINE=InnoDB; INSERT INTO semchave VALUES ('oi'), ('oi');
CREATE TABLE registro (quando datetime DEFAULT CURRENT_TIMESTAMP, o_que text) ENGINE=InnoDB;
CREATE TABLE vigiada (id int PRIMARY KEY, v int) ENGINE=InnoDB; INSERT INTO vigiada VALUES (1, 1), (2, 2);
CREATE TRIGGER vigia AFTER UPDATE ON vigiada FOR EACH ROW INSERT INTO registro (o_que) VALUES ('UPDATE');
CREATE VIEW contas AS SELECT id, nome, senha AS apelido FROM clientes;
CREATE VIEW resumo AS SELECT estado, count(*) AS n, sum(total) AS soma FROM pedidos GROUP BY estado;
CREATE DATABASE outra; CREATE TABLE outra.avisos (id int PRIMARY KEY, dados json) ENGINE=InnoDB; INSERT INTO outra.avisos VALUES (1, '{"nome": "Ana", "senha": "escondida-9"}'); GRANT ALL ON outra.* TO 'loja'@'%';
USE vendas;
CREATE FUNCTION apagar_tudo() RETURNS int DETERMINISTIC MODIFIES SQL DATA RETURN 1;
-- Grava uma linha e só depois falha.
DELIMITER //
CREATE PROCEDURE fechar() MODIFIES SQL DATA BEGIN INSERT INTO registro (o_que) VALUES ('fechar'); INSERT INTO falta VALUES (1); END//
DELIMITER ;
