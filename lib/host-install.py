"""同じディレクトリでホストの配置ファイルを準備してから置き換える。"""

from contextlib import ExitStack, contextmanager
import ctypes
import errno
import os
import secrets
import shutil
import stat
import subprocess
import sys


class MacAccess:
    def __init__(self):
        self.lib = ctypes.CDLL(None, use_errno=True)
        pointer, integer = ctypes.c_void_p, ctypes.c_int
        self.lib.filesec_init.restype = pointer
        self.lib.filesec_free.argtypes = (pointer,)
        self.lib.filesec_free.restype = None
        self.lib.filesec_set_property.argtypes = (pointer, integer, pointer)
        self.lib.openx_np.argtypes = (ctypes.c_char_p, integer, pointer)
        self.lib.acl_from_text.argtypes = (ctypes.c_char_p,)
        self.lib.acl_from_text.restype = pointer
        self.lib.acl_get_fd.argtypes = (integer,)
        self.lib.acl_get_fd.restype = pointer
        self.lib.acl_to_text.argtypes = (pointer, pointer)
        self.lib.acl_to_text.restype = pointer
        self.lib.acl_set_fd.argtypes = (integer, pointer)
        self.lib.acl_free.argtypes = (pointer,)
        self.lib.fcopyfile.argtypes = (integer, integer, pointer, ctypes.c_uint32)
        self.lib.faccessat.argtypes = (integer, ctypes.c_char_p, integer, integer)

    @staticmethod
    def check(result):
        if result == -1 or result is None:
            error = ctypes.get_errno()
            raise OSError(error, os.strerror(error))
        return result

    @contextmanager
    def acl(self, fd=None, *, inherit=True):
        value = self.lib.acl_get_fd(fd) if fd is not None else None
        if fd is None or (not value and ctypes.get_errno() == errno.ENOENT):
            text = b"!#acl 1\n" if inherit else b"!#acl 1 no_inherit\n"
            value = self.lib.acl_from_text(text)
        self.check(value)
        try:
            yield value
        finally:
            self.lib.acl_free(value)

    def acl_text(self, fd):
        with self.acl(fd) as value:
            text = self.check(self.lib.acl_to_text(value, None))
            try:
                return ctypes.string_at(text)
            finally:
                self.lib.acl_free(text)

    def check_directory(self, directory):
        # AT_FDCWD、_RMFILE_OK、AT_EACCESS。実行者が子を削除できるか OS に確認する。
        result = self.lib.faccessat(-2, os.fsencode(directory), 1 << 14, 0x10)
        if result == -1:
            error = ctypes.get_errno()
            raise OSError(error, f"置き場で子を削除できません: {os.strerror(error)}")

    def open_private(self, path, flags):
        # open のあとに権限を狭めても、すでに開かれたファイル記述子は無効にできない。
        # FILESEC_MODE (4) と FILESEC_ACL (5) を作成時にまとめて渡す。
        attributes = self.check(self.lib.filesec_init())
        try:
            mode = ctypes.c_uint16(0o600)
            self.check(self.lib.filesec_set_property(attributes, 4, ctypes.byref(mode)))
            with self.acl(inherit=False) as value:
                self.check(self.lib.filesec_set_property(attributes, 5, ctypes.byref(ctypes.c_void_p(value))))
                return self.check(self.lib.openx_np(os.fsencode(path), flags, attributes))
        finally:
            self.lib.filesec_free(attributes)

    def copy_xattrs(self, source_fd, staged_fd):
        self.check(self.lib.fcopyfile(source_fd, staged_fd, None, 4))  # COPYFILE_XATTR

    def apply_acl(self, staged_fd, previous_fd=None):
        with self.acl(previous_fd) as value:
            self.check(self.lib.acl_set_fd(staged_fd, value))


POSIX_ACL = "system.posix_acl_access"


def linux_acl(path_or_fd):
    # POSIX ACL と異なる形式を安全に保てるか判断できなければ、作成前に止める。
    for name in ("system.nfs4_acl", "system.cifs_acl", "system.richacl"):
        try:
            os.getxattr(path_or_fd, name)
        except OSError as error:
            if error.errno not in (errno.ENODATA, errno.ENOTSUP):
                raise
        else:
            raise OSError(f"アクセス ACL を引き継げません（{name}）")
    try:
        return os.getxattr(path_or_fd, POSIX_ACL)
    except OSError as error:
        if error.errno != errno.ENODATA:
            raise OSError("POSIX ACL の有無を確認できません") from error
        return None


def apply_linux_acl(fd, acl):
    if acl is not None:
        os.setxattr(fd, POSIX_ACL, acl)
    else:
        try:
            os.removexattr(fd, POSIX_ACL)
        except OSError as error:
            if error.errno != errno.ENODATA:
                raise


def preserve_access(fd, previous, previous_fd, mac, acl):
    before = os.fstat(fd)
    owner = (previous.st_uid, previous.st_gid)
    if before.st_uid != previous.st_uid:
        # 所有者を切り替える前に、元の所有者が一時ファイルへ書ける状態を避ける。
        os.fchmod(fd, 0)
    if (before.st_uid, before.st_gid) != owner:
        os.fchown(fd, *owner)
    mode = stat.S_IMODE(previous.st_mode)
    if mac is None:
        # 親の ACL が残ったまま、一時ファイルのマスクを広げない。
        apply_linux_acl(fd, acl)
    else:
        # 拒否 ACL が効いていることを確認してから、モードを戻す。
        acl = mac.acl_text(previous_fd)
        mac.apply_acl(fd, previous_fd)
        if mac.acl_text(fd) != acl:
            raise OSError("アクセス ACL を引き継げません")
    os.fchmod(fd, mode)
    after = os.fstat(fd)
    if (after.st_uid, after.st_gid, stat.S_IMODE(after.st_mode)) != (*owner, mode):
        raise OSError("所有者・グループ・権限を引き継げません")
    if mac is None:
        acl_matches = linux_acl(fd) == acl
    else:
        acl_matches = mac.acl_text(fd) == acl
    if not acl_matches:
        raise OSError("アクセス ACL を引き継げません")


def cleanup(path, fd, mac):
    try:
        os.unlink(path)
    except PermissionError:
        installer = os.geteuid()
        if os.fstat(fd).st_uid != installer:
            # sticky bit のある置き場では、一時ファイルの所有者が削除できる。
            os.fchown(fd, installer, -1)
        elif mac is None:
            raise
        if mac is not None:
            # 後から開けない権限でも、作成時に開いた記述子から ACL を外せる。
            os.fchmod(fd, 0)
            mac.apply_acl(fd)
        os.unlink(path)


def check_destination(path, previous):
    try:
        current = os.lstat(path)
    except FileNotFoundError:
        current = None
    if previous is None and current is None:
        return
    if previous is not None and current is not None:
        if (previous.st_dev, previous.st_ino, previous.st_ctime_ns) == (
            current.st_dev, current.st_ino, current.st_ctime_ns
        ):
            return
    raise OSError("配置先が処理中に変わりました")


def install(src, dst, directory, executable):
    mac = MacAccess() if sys.platform == "darwin" else None
    with ExitStack() as files:
        previous = previous_fd = acl = None
        try:
            previous_fd = os.open(dst, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        except FileNotFoundError:
            pass
        else:
            files.callback(os.close, previous_fd)
            previous = os.fstat(previous_fd)
            if not stat.S_ISREG(previous.st_mode):
                raise OSError("配置先が通常のファイルではありません")
            if os.geteuid() not in (0, previous.st_uid):
                raise OSError("配置先の所有者を引き継げません")
        if mac is not None:
            mac.check_directory(directory)
        else:
            acl = linux_acl(previous_fd if previous is not None else directory)

        source = files.enter_context(open(src, "rb"))
        # 新規配置では cp と同じように、作成時に OS が umask や親の ACL を適用する。
        source_mode = os.fstat(source.fileno()).st_mode & (0o1777 if mac else 0o777)
        temporary = os.path.join(directory, ".host." + secrets.token_hex(12))
        flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_CLOEXEC
        try:
            if mac is not None and previous is not None:
                staged_fd = mac.open_private(temporary, flags)
            else:
                staged_fd = os.open(temporary, flags, 0o600 if previous is not None else source_mode)
        except OSError as error:
            raise OSError(f"一時ファイルを作れません: {error}") from error
        files.callback(os.close, staged_fd)

        try:
            if previous is not None:
                initial = os.fstat(staged_fd)
                inherited = mac is not None and mac.acl_text(staged_fd).splitlines()[1:]
                if initial.st_uid != os.geteuid() or initial.st_mode & 0o077 or inherited:
                    raise OSError("一時ファイルへのアクセスを制限できません")
            # 作成時の記述子から書くので、結果のモードに書き込み権限がなくても配置できる。
            with os.fdopen(os.dup(staged_fd), "wb") as staged:
                shutil.copyfileobj(source, staged)
            if mac is not None:
                mac.copy_xattrs(source.fileno(), staged_fd)
            if previous is not None:
                preserve_access(staged_fd, previous, previous_fd, mac, acl)
            if executable == "yes" and not os.access(temporary, os.X_OK):
                subprocess.run(["chmod", "755", temporary], check=True)
            check_destination(dst, previous)
            subprocess.run(["mv", "-f", temporary, dst], check=True)
        except BaseException:
            cleanup(temporary, staged_fd, mac)
            raise


if __name__ == "__main__":
    try:
        install(*sys.argv[1:])
    except (OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"{sys.argv[2]}: {error}")
